require "rails_helper"

RSpec.describe BulkPushSender do
  let(:sender) { described_class.new(title: "Nova versão", body: "Veja", url: "/plans", tag: "announcement-1") }

  def with_env(vars)
    original = vars.keys.to_h { |k| [ k, ENV[k] ] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    original.each { |k, v| ENV[k] = v }
  end

  it "sem nenhum canal configurado não envia nada (e não quebra)" do
    with_env("VAPID_PUBLIC_KEY" => nil, "VAPID_PRIVATE_KEY" => nil, "APNS_KEY_P8" => nil, "FCM_PROJECT_ID" => nil) do
      user = create(:user).tap { |u| u.update_columns(apns_token: "a", fcm_token: "f") }
      expect(sender.deliver([ user ])).to eq(delivered: 0, failed: 0)
    end
  end

  it "Android: uma pessoa entregue; token morto é apagado" do
    with_env("VAPID_PUBLIC_KEY" => nil, "APNS_KEY_P8" => nil, "FCM_PROJECT_ID" => "geomatch") do
      fcm = instance_double(FCM)
      allow(FCM).to receive(:new).and_return(fcm)
      alive = create(:user).tap { |u| u.update_columns(fcm_token: "vivo") }
      dead  = create(:user).tap { |u| u.update_columns(fcm_token: "morto") }
      allow(fcm).to receive(:send_v1) do |message|
        message[:token] == "vivo" ? { status_code: 200 } : { status_code: 404, body: '{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}' }
      end

      expect(sender.deliver([ alive, dead ])).to eq(delivered: 1, failed: 1)
      expect(fcm).to have_received(:send_v1).with(token: "vivo", notification: { title: "Nova versão", body: "Veja" },
                                                  data: { path: "/plans", url: "/plans" })
      expect(dead.reload.fcm_token).to be_nil
      expect(alive.reload.fcm_token).to eq("vivo")
      expect(FCM).to have_received(:new).once # um cliente para o lote
    end
  end

  it "iPhone: uma conexão para o lote; token morto é apagado" do
    with_env("VAPID_PUBLIC_KEY" => nil, "FCM_PROJECT_ID" => nil, "APNS_KEY_P8" => "abc", "APNS_KEY_ID" => "K", "APNS_TEAM_ID" => "T") do
      connection = double("apns", close: nil)
      allow(Apnotic::Connection).to receive(:new).and_return(connection)
      alive = create(:user).tap { |u| u.update_columns(apns_token: "vivo") }
      dead  = create(:user).tap { |u| u.update_columns(apns_token: "morto") }
      allow(connection).to receive(:push) do |notification|
        if notification.token == "vivo"
          double(ok?: true)
        else
          double(ok?: false, status: "410", body: { "reason" => "Unregistered" })
        end
      end

      expect(sender.deliver([ alive, dead ])).to eq(delivered: 1, failed: 1)
      sender.close

      expect(Apnotic::Connection).to have_received(:new).once
      expect(connection).to have_received(:close)
      expect(dead.reload.apns_token).to be_nil
    end
  end
end
