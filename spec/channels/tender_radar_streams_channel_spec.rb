require "rails_helper"

RSpec.describe TenderRadarStreamsChannel, type: :channel do
  let(:stream) { Turbo::StreamsChannel.signed_stream_name(:tender_radar) }

  it "deixa quem vê o radar assinar" do
    stub_connection current_user: create(:user, :admin)
    subscribe(signed_stream_name: stream)
    expect(subscription).to be_confirmed
    expect(subscription).to have_stream_from("tender_radar")
  end

  it "recusa quem não pode ver a área, mesmo com o nome assinado" do
    stub_connection current_user: create(:user, :comercial)
    subscribe(signed_stream_name: stream)
    expect(subscription).to be_rejected
  end
end
