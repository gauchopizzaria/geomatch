# Chaves Pix aceitas no saque: CPF, celular, e-mail e aleatória (EVP).
#
#   PixKey.normalize("phone", "(73) 99999-1234")  # => "+5573999991234"
#   PixKey.normalize("cpf", "529.982.247-25")     # => "52998224725"
#   PixKey.normalize("cpf", "111.111.111-11")     # => nil (inválida)
#   PixKey.mask("cpf", "52998224725")             # => "•••.982.247-••"
#
# O formato normalizado é o que vai para o banco e para o Inter
# (ver PixPayout::InterAdapter.normalize_key, que aceita os mesmos formatos).
module PixKey
  TYPES  = %w[cpf phone email random].freeze
  LABELS = { "cpf" => "CPF", "phone" => "Celular", "email" => "E-mail", "random" => "Aleatória", "cnpj" => "CNPJ" }.freeze

  EMAIL_RE = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/
  EVP_RE   = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
  EMAIL_MAX = 77 # tamanho máximo de chave e-mail no DICT

  module_function

  def label(type) = LABELS.fetch(type.to_s, type.to_s)

  # Chave no formato canônico, ou nil se não for uma chave válida desse tipo
  def normalize(type, value)
    raw = value.to_s.strip
    case type.to_s
    when "cpf"
      digits = raw.gsub(/\D/, "")
      valid_cpf?(digits) ? digits : nil
    when "phone"
      digits = raw.gsub(/\D/, "")
      digits = digits.delete_prefix("55") if digits.length >= 12 && digits.start_with?("55")
      # DDD (11–99) + 8 dígitos (fixo) ou 9 começando com 9 (celular)
      valid = digits.match?(/\A[1-9][1-9]\d{8}\z/) || digits.match?(/\A[1-9][1-9]9\d{8}\z/)
      valid ? "+55#{digits}" : nil
    when "email"
      email = raw.downcase
      email.match?(EMAIL_RE) && email.length <= EMAIL_MAX ? email : nil
    when "random"
      key = raw.downcase
      key.match?(EVP_RE) ? key : nil
    end
  end

  def valid_cpf?(value)
    digits = value.to_s.gsub(/\D/, "")
    return false unless digits.length == 11 && digits.squeeze.length > 1

    numbers = digits.chars.map(&:to_i)
    [ 9, 10 ].all? do |size|
      sum   = numbers.first(size).each_with_index.sum { |digit, index| digit * (size + 1 - index) }
      check = (sum * 10) % 11
      check = 0 if check == 10
      check == numbers[size]
    end
  end

  # Para mostrar inteira (o próprio dono vendo a chave dele)
  def format(type, value)
    v = value.to_s
    case type.to_s
    when "cpf"
      d = v.gsub(/\D/, "")
      d.length == 11 ? "#{d[0, 3]}.#{d[3, 3]}.#{d[6, 3]}-#{d[9, 2]}" : v
    when "phone"
      d = v.gsub(/\D/, "").delete_prefix("55")
      return v unless d.length.between?(10, 11)

      "(#{d[0, 2]}) #{d[2..-5]}-#{d[-4..]}"
    else v
    end
  end

  # Para mostrar a terceiros (admin, extrato): esconde o começo e o fim
  def mask(type, value)
    v = value.to_s
    case type.to_s
    when "cpf"
      d = v.gsub(/\D/, "")
      d.length == 11 ? "•••.#{d[3, 3]}.#{d[6, 3]}-••" : "•••"
    when "phone"
      d = v.gsub(/\D/, "").delete_prefix("55")
      d.length >= 10 ? "(#{d[0, 2]}) •••••-#{d[-4..]}" : "•••"
    when "email"
      user, domain = v.split("@", 2)
      domain ? "#{user.to_s[0]}•••@#{domain}" : "•••"
    else
      v.length > 8 ? "#{v[0, 4]}…#{v[-4..]}" : "•••"
    end
  end

  # Nome completo informado no saque precisa ser o do perfil: o primeiro nome do perfil
  # tem que aparecer nele (sem diferenciar acento e maiúscula)
  def name_matches_profile?(full_name, profile_name)
    first = simplify(profile_name).split.first
    return true if first.blank? # perfil sem nome: nada a comparar

    simplify(full_name).split.include?(first)
  end

  def simplify(text)
    I18n.transliterate(text.to_s).downcase.gsub(/[^a-z\s]/, " ").squish
  end
end
