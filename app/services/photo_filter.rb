require "open3"

# Filtro de fotos (item 11 do documento do painel do ADM 2).
#
# A Amazon Rekognition dá uma nota de certeza de nudez (0 a 100). A nota decide:
#   abaixo de photo_filter_review_min (50)  → a foto aparece na hora
#   de review_min até photo_filter_block_min → fica guardada na fila do Samuel
#   a partir de block_min (90)               → barrada; a pessoa recebe o motivo
# Roupa de banho, roupa íntima, costas nuas, peito masculino e beijo não contam:
# num app de praia e festa o biquíni passa, a nudez não.
#
# Vem DESLIGADO. Só liga com as três coisas:
#   1. chaves da Amazon no ambiente (RekognitionClient.configured?)
#   2. tabela photo_reviews criada (SQL na migration 20261229130000)
#   3. "photo_filter_enabled" ligado pelo dono na Central (tela Fotos) — depois de a
#      Política de Privacidade citar a Amazon como empresa que recebe as fotos.
module PhotoFilter
  Result = Struct.new(:decision, :score, :labels, :note, keyword_init: true) do
    def pass?        = decision == :pass
    def review?      = decision == :review
    def block?       = decision == :block
    def unavailable? = decision == :unavailable
  end

  MAX_BYTES  = 5.megabytes # limite da Amazon para imagem enviada direto
  MAX_SIDE   = 1280        # "uma cópia menor em JPG"
  NUDITY     = /explicit|nudity|sexual|exposed|genital|nipple|buttock|intimate/i
  NOT_NUDITY = /swimwear|underwear|kiss|bare back|(?<!fe)male nipple|suggestive/i

  module_function

  def configured?
    RekognitionClient.configured?
  end

  def enabled?
    configured? && PhotoReview.available? && AppConfig.app(:photo_filter_enabled) == true
  end

  def review_min = AppConfig.app(:photo_filter_review_min).to_f
  def block_min  = AppConfig.app(:photo_filter_block_min).to_f

  # Arquivo enviado (ActionDispatch::Http::UploadedFile) ou caminho + tipo
  def check_upload(file)
    file.tempfile.rewind if file.respond_to?(:tempfile)
    path = file.respond_to?(:tempfile) ? file.tempfile.path : file.path
    check_path(path, file.content_type.to_s)
  end

  def check_blob(blob)
    blob.open { |file| check_path(file.path, blob.content_type.to_s) }
  rescue ActiveStorage::FileNotFoundError, ActiveStorage::IntegrityError => e
    Result.new(decision: :review, score: nil, labels: [], note: "Arquivo não abriu (#{e.class.name.demodulize}). Confira à mão.")
  end

  def check_path(path, content_type)
    return check_video(path) if content_type.start_with?("video/")

    bytes = jpeg_copy(path, content_type)
    return Result.new(decision: :review, score: nil, labels: [], note: "Formato que a Amazon não lê. Confira à mão.") if bytes.nil?

    decide(client.detect_moderation_labels(bytes))
  rescue RekognitionClient::Error => e
    Rails.logger.warn "[PhotoFilter] Amazon fora: #{e.message}"
    Result.new(decision: :unavailable, score: nil, labels: [], note: "A Amazon não respondeu. A foto espera na fila.")
  end

  # Vídeo do story: confere algumas imagens tiradas do vídeo. Sem ffmpeg no servidor,
  # o vídeo vai para a fila (nunca aparece sem conferir).
  def check_video(path)
    return Result.new(decision: :review, score: nil, labels: [], note: "Vídeo: o servidor não tira imagens do vídeo. Confira à mão.") unless ffmpeg?

    Dir.mktmpdir("gm-frames") do |dir|
      _out, status = Open3.capture2e("ffmpeg", "-v", "error", "-i", path, "-vf", "fps=1/3,scale='min(#{MAX_SIDE},iw)':-2",
                                     "-frames:v", "5", File.join(dir, "f%02d.jpg"))
      frames = Dir[File.join(dir, "*.jpg")].sort
      return Result.new(decision: :review, score: nil, labels: [], note: "Não deu para tirar imagens do vídeo. Confira à mão.") if !status.success? || frames.empty?

      results = frames.map { |frame| decide(client.detect_moderation_labels(File.binread(frame))) }
      worst = results.max_by { |r| r.score.to_f }
      worst.note = "Vídeo: #{frames.size} imagens conferidas."
      worst
    end
  end

  def decide(labels)
    labels = Array(labels).map { |l| l.slice("Name", "ParentName", "Confidence") }
    score = labels.select { |l| nudity?(l) }.map { |l| l["Confidence"].to_f }.max.to_f.round(2)
    decision = if score >= block_min then :block
    elsif score >= review_min then :review
    else :pass
    end
    Result.new(decision: decision, score: score, labels: labels.sort_by { |l| -l["Confidence"].to_f }.first(8), note: nil)
  end

  def nudity?(label)
    name = label["Name"].to_s
    return false if name.match?(NOT_NUDITY)

    name.match?(NUDITY) || label["ParentName"].to_s.match?(NUDITY)
  end

  # Cópia JPG de até 1280 px. Se nenhuma biblioteca de imagem funcionar, manda o
  # original quando a Amazon aceita (JPG/PNG até 5 MB); senão nil (vai para a fila).
  def jpeg_copy(path, content_type)
    [ ImageProcessing::Vips, ImageProcessing::MiniMagick ].each do |processor|
      out = processor.source(path).resize_to_limit(MAX_SIDE, MAX_SIDE).convert("jpg").saver(quality: 85).call
      bytes = File.binread(out.path)
      return bytes if bytes.bytesize.between?(1, MAX_BYTES)
    rescue StandardError, LoadError
      next
    ensure
      out&.close! if out.respond_to?(:close!)
    end
    raw = File.binread(path)
    %w[image/jpeg image/jpg image/png].include?(content_type) && raw.bytesize <= MAX_BYTES ? raw : nil
  end

  def ffmpeg?
    return @ffmpeg unless @ffmpeg.nil?

    @ffmpeg = system("ffmpeg", "-version", out: File::NULL, err: File::NULL) ? true : false
  rescue StandardError
    @ffmpeg = false
  end

  def client
    RekognitionClient.new
  end
end
