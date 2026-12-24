require "rails_helper"

# Stories sem coordenada exata e só de quem pode ser visto (Passo 3 das correções LGPD)
RSpec.describe "Stories: privacidade", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:me) { create(:user, onboarding_completed: true, plan: free_plan, username: "Ana Paula Souza", latitude: -14.7855, longitude: -39.2806) }

  def png
    Rack::Test::UploadedFile.new(StringIO.new("\x89PNG\r\n\x1a\n".b + "0" * 64), "image/png", original_filename: "s.png")
  end

  def story_by(author, lat: -14.786, lng: -39.281, at: 1.hour.ago)
    story = author.stories.new(caption: "oi", latitude: lat, longitude: lng)
    story.media.attach(io: StringIO.new("\x89PNG\r\n\x1a\n".b + "0" * 64), filename: "s.png", content_type: "image/png")
    story.save!
    story.update_column(:created_at, at)
    story
  end

  def author(**attrs)
    create(:user, onboarding_completed: true, plan: free_plan, username: "Carlos Eduardo Lima", latitude: -14.786, longitude: -39.281, **attrs)
  end

  before { sign_in me, scope: :user }

  it "o JSON só tem a lista fechada de campos, sem nenhuma coordenada" do
    story_by(author)
    get "/stories", headers: { "Accept" => "application/json" }

    item = response.parsed_body.first
    expect(item.keys).to match_array(%w[id caption created_at user_id user_name user_first_name user_avatar_url media_url media_type])
    expect(response.body).not_to match(/latitude|longitude|distance|bearing/)
    expect(item["user_name"]).to eq("Carlos")
  end

  it "publicar também não devolve coordenadas" do
    post "/stories", params: { story: { caption: "praia", media: png } }

    expect(response).to have_http_status(:created)
    expect(response.body).not_to match(/latitude|longitude/)
  end

  it "esconde stories de bloqueados (nos dois sentidos), ocultos, banidos, congelados e sem localização" do
    visible = story_by(author)
    blocked = author; story_by(blocked); me.blocks_sent.create!(blocked: blocked)
    blocker = author; story_by(blocker); blocker.blocks_sent.create!(blocked: me)
    story_by(author(invisible: true))
    story_by(author(banned_at: Time.current))
    story_by(author(share_location: false))
    frozen = author
    story_by(frozen)
    frozen.update_column(:frozen_at, Time.current) if frozen.has_attribute?(:frozen_at)
    own = story_by(me)

    get "/stories", headers: { "Accept" => "application/json" }

    expect(response.parsed_body.map { |s| s["id"] }).to match_array([ visible.id, own.id ])
  end

  it "recusa arquivo de tipo não aceito e grande demais" do
    story = me.stories.new
    story.media.attach(io: StringIO.new("%PDF-1.4"), filename: "a.pdf", content_type: "application/pdf")
    expect(story).not_to be_valid
    expect(story.errors[:media].join).to include("precisa ser uma foto")

    big = me.stories.new
    big.media.attach(io: StringIO.new("0"), filename: "a.jpg", content_type: "image/jpeg")
    allow(big.media).to receive(:byte_size).and_return(Story::MAX_IMAGE_SIZE + 1)
    expect(big).not_to be_valid
    expect(big.errors[:media].join).to include("grande demais")
  end

  it "a limpeza apaga stories mais antigos que o prazo (padrão 30 dias), com simulação" do
    old = story_by(author, at: 31.days.ago)
    recent = story_by(author, at: 29.days.ago)

    expect(PurgeOldStoriesJob.perform_now(dry_run: true)).to eq(1)
    expect(Story.exists?(old.id)).to be(true)

    expect(PurgeOldStoriesJob.perform_now).to eq(1)
    expect(Story.exists?(old.id)).to be(false)
    expect(Story.exists?(recent.id)).to be(true)
  end
end
