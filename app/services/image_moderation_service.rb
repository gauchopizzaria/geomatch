require "open-uri"

class ImageModerationService
  # Níveis de SafeSearch que configuram rejeição automática
  REJECT_LIKELIHOODS = %i[POSSIBLE LIKELY VERY_LIKELY].freeze

  # Ponto de entrada do KYC: analisa frente, verso e selfie em uma única chamada batch.
  def self.analyze_kyc(document_front_url:, document_back_url:, selfie_url:, expected_name:, expected_birthdate: nil)
    annotator = Google::Cloud::Vision.image_annotator

    front_content  = URI.open(document_front_url)  { |f| f.read }
    back_content   = URI.open(document_back_url)   { |f| f.read }
    selfie_content = URI.open(selfie_url)          { |f| f.read }

    vision_response = annotator.batch_annotate_images(
      requests: [
        {
          image:    { content: front_content },
          features: [{ type: :SAFE_SEARCH_DETECTION }, { type: :TEXT_DETECTION }]
        },
        {
          image:    { content: back_content },
          features: [{ type: :SAFE_SEARCH_DETECTION }, { type: :TEXT_DETECTION }]
        },
        {
          image:    { content: selfie_content },
          features: [{ type: :SAFE_SEARCH_DETECTION }, { type: :FACE_DETECTION }]
        }
      ]
    )

    front_r, back_r, selfie_r = vision_response.responses

    # --- 1. SafeSearch nas 3 imagens ---
    [
      [front_r,  "document_front"],
      [back_r,   "document_back"],
      [selfie_r, "selfie_with_document"]
    ].each do |response, source|
      safe = response.safe_search_annotation
      next unless safe && [safe.adult, safe.violence, safe.racy].any? { |l| REJECT_LIKELIHOODS.include?(l) }

      Rails.logger.info "[ImageModerationService] Conteúdo explícito em #{source}"
      return { status: :rejected, score: 0.1, details: { reason: "explicit_content", source: source } }
    end

    # --- 2. OCR: nome do usuário deve constar na frente ou no verso do documento ---
    front_text   = normalize(front_r.text_annotations.first&.description.to_s)
    back_text    = normalize(back_r.text_annotations.first&.description.to_s)
    combined_ocr = "#{front_text} #{back_text}"

    # Nome e sobrenome precisam aparecer; só o primeiro nome (ou perfil com um nome só)
    # vai para revisão manual — nunca aprova sozinho
    name_match = name_check(combined_ocr, expected_name)
    if name_match == :none
      Rails.logger.info "[ImageModerationService] Nome do perfil não encontrado no documento."
      return {
        status:  :rejected,
        score:   0.0,
        details: { reason: "name_not_found_in_document" }
      }
    end

    # --- 3. Rosto presente na selfie ---
    if selfie_r.face_annotations.empty?
      Rails.logger.info "[ImageModerationService] Nenhum rosto detectado na selfie."
      return { status: :rejected, score: 0.0, details: { reason: "no_face_in_selfie" } }
    end

    # --- TODO: AWS Rekognition — comparação facial (Face Match) ---
    # Quando integrado, chamar aqui:
    #
    #   rekognition = Aws::Rekognition::Client.new(region: ENV['AWS_REGION'])
    #   result = rekognition.compare_faces(
    #     source_image: { bytes: front_content },   # rosto extraído da frente do documento
    #     target_image: { bytes: selfie_content },  # selfie do usuário
    #     similarity_threshold: 80.0
    #   )
    #   top_match = result.face_matches.max_by(&:similarity)
    #   if top_match.nil? || top_match.similarity < 80.0
    #     return { status: :rejected, score: 0.2, details: { reason: "face_mismatch" } }
    #   end
    # --- fim TODO ---

    # --- 4. Data de nascimento (idade mínima) ---
    # Lê as datas do documento. A de nascimento é a mais antiga (as outras são de
    # emissão/validade). Indício de menor de 18 ou data diferente do cadastro: nunca
    # aprova sozinho, vai para revisão manual.
    birth_check = birthdate_check(combined_ocr, expected_birthdate)
    if birth_check
      Rails.logger.info "[ImageModerationService] Data de nascimento exige revisão manual: #{birth_check}"
      return { status: :manual_review, score: 0.5, details: { reason: birth_check } }
    end

    if name_match == :partial
      Rails.logger.info "[ImageModerationService] Só parte do nome confirmada: revisão manual."
      return { status: :manual_review, score: 0.5, details: { reason: "name_partial_match" } }
    end

    Rails.logger.info "[ImageModerationService] KYC aprovado para '#{expected_name}'."
    { status: :approved, score: 0.99, details: { reason: "verified" } }

  rescue StandardError => e
    Rails.logger.error "[ImageModerationService] Erro na Google Vision API: #{e.class} — #{e.message}"
    { status: :manual_review, score: 0.0, details: { reason: "api_error", error: e.message } }
  end

  # ---- helpers privados ----

  def self.normalize(str)
    str.to_s
       .unicode_normalize(:nfd)
       .gsub(/\p{Mn}/, "")
       .downcase
  end
  private_class_method :normalize

  # :full (nome e sobrenome no documento), :partial (só o primeiro nome, ou o perfil
  # tem um nome só) ou :none. Sem nome no perfil: :partial (revisão manual).
  def self.name_check(text, expected_name)
    words = normalize(expected_name).scan(/[a-z]+/).reject { |w| w.length < 2 }
    return :partial if words.empty?

    present = ->(word) { text.match?(/\b#{Regexp.escape(word)}\b/) }
    return :none unless present.call(words.first)
    return :partial if words.size < 2

    present.call(words.last) ? :full : :partial
  end
  private_class_method :name_check

  DATE_PATTERN = %r{\b(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})\b}

  # Datas dd/mm/aaaa (ou com . e -) válidas, entre 1900 e hoje
  def self.document_dates(text)
    text.to_s.scan(DATE_PATTERN).filter_map do |day, month, year|
      date = Date.new(year.to_i, month.to_i, day.to_i)
      date if date.between?(User::MIN_BIRTHDATE, Date.current)
    rescue Date::Error
      nil
    end.uniq
  end

  # nil = tudo certo; senão, o motivo da revisão manual
  def self.birthdate_check(text, expected_birthdate)
    dates = document_dates(text)
    return nil if dates.empty? # não deu para ler: segue a análise como antes

    document_birthdate = dates.min
    return "document_underage" unless User.adult_birthdate?(document_birthdate)
    # Sem data no cadastro não dá para comparar: uma pessoa confere
    return "profile_birthdate_missing" if expected_birthdate.blank?
    return "birthdate_mismatch" unless dates.include?(expected_birthdate.to_date)

    nil
  end
  private_class_method :birthdate_check
end
