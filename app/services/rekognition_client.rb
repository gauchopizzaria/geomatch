require "net/http"
require "aws-sigv4"

# Chamada direta à Amazon Rekognition (DetectModerationLabels), assinada com SigV4 —
# sem a gem aws-sdk-rekognition. Usada só pelo PhotoFilter (item 11 do painel).
#
# Chaves: REKOGNITION_ACCESS_KEY_ID / REKOGNITION_SECRET_ACCESS_KEY / REKOGNITION_REGION
# (ou as AWS_* padrão). Sem elas, configured? é false e nada é enviado.
class RekognitionClient
  class Error < StandardError; end

  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 6

  def self.configured?
    access_key.present? && secret_key.present?
  end

  def self.access_key = ENV["REKOGNITION_ACCESS_KEY_ID"].presence || ENV["AWS_ACCESS_KEY_ID"].presence
  def self.secret_key = ENV["REKOGNITION_SECRET_ACCESS_KEY"].presence || ENV["AWS_SECRET_ACCESS_KEY"].presence
  def self.region     = ENV["REKOGNITION_REGION"].presence || ENV["AWS_REGION"].presence || "us-east-1"

  # bytes: JPG ou PNG de até 5 MB. Devolve [{ "Name", "ParentName", "Confidence" }, ...]
  def detect_moderation_labels(bytes, min_confidence: 40)
    raise Error, "Rekognition sem chaves" unless self.class.configured?

    endpoint = URI("https://rekognition.#{self.class.region}.amazonaws.com/")
    body = { "Image" => { "Bytes" => Base64.strict_encode64(bytes) }, "MinConfidence" => min_confidence }.to_json
    headers = {
      "content-type" => "application/x-amz-json-1.1",
      "x-amz-target" => "RekognitionService.DetectModerationLabels"
    }
    signed = signer.sign_request(http_method: "POST", url: endpoint.to_s, headers: headers, body: body)

    http = Net::HTTP.new(endpoint.host, endpoint.port)
    http.use_ssl = true
    http.open_timeout = OPEN_TIMEOUT
    http.read_timeout = READ_TIMEOUT
    request = Net::HTTP::Post.new(endpoint)
    headers.merge(signed.headers).each { |k, v| request[k] = v }
    request.body = body

    response = http.request(request)
    raise Error, "Rekognition HTTP #{response.code}: #{response.body.to_s[0, 200]}" unless response.is_a?(Net::HTTPSuccess)

    Array(JSON.parse(response.body)["ModerationLabels"])
  rescue Error
    raise
  rescue StandardError => e
    raise Error, "#{e.class}: #{e.message}"
  end

  private

  def signer
    Aws::Sigv4::Signer.new(
      service: "rekognition", region: self.class.region,
      access_key_id: self.class.access_key, secret_access_key: self.class.secret_key
    )
  end
end
