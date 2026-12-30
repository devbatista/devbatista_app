require "rails_helper"

RSpec.describe TenderRadarJob do
  it "está agendado nos dias úteis às 06:40, horário de Brasília" do
    schedule = YAML.load_file(Rails.root.join("config/schedule.yml"))
    expect(schedule.fetch("radar_licitacoes")).to include("cron" => "40 6 * * 1-5 America/Sao_Paulo", "class" => "TenderRadarJob")
  end

  it "a agendada não roda em feriado nacional; o Buscar agora roda" do
    radar = instance_double(TenderRadar, run: nil)
    allow(TenderRadar).to receive(:new).and_return(radar)

    travel_to(Time.zone.parse("2026-12-25 06:40")) do
      described_class.perform_now
      expect(TenderRadar).not_to have_received(:new)

      user = create(:user)
      described_class.perform_now("manual", user.id)
      expect(TenderRadar).to have_received(:new).with(trigger: "manual", user: user)
    end
  end

  it "não repete pelo Sidekiq" do
    expect(described_class.sidekiq_options_hash).to include("retry" => false)
  end
end
