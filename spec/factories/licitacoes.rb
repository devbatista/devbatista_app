FactoryBot.define do
  factory :tender_run do
    status { "complete" }
    started_at { 1.hour.ago }
    finished_at { 50.minutes.ago }
    deadline_until { Date.current + 60 }
    total_pages { 2 }
    pages_read { 2 }
    fetched_count { 100 }
    keyword_count { 6 }
    passed_count { 4 }
    new_count { 2 }
  end

  factory :tender do
    sequence(:pncp_control_number) { |n| "12345678000195-1-#{n.to_s.rjust(6, '0')}/2026" }
    subject { "Desenvolvimento de sistema web de protocolo" }
    agency_name { "MUNICIPIO DE EXEMPLO" }
    agency_cnpj { "12345678000195" }
    city { "Exemplo" }
    state { "MG" }
    estimated_value_cents { 4_800_000 }
    proposals_close_at { 10.days.from_now }
    year { 2026 }
    sequence(:sequence_number)
    content_digest { Digest::SHA256.hexdigest(subject) }
    screening { "passed" }
    matched_keywords { [ "sistema" ] }

    trait :filtered do
      screening { "discarded" }
      discard_reason { "short_deadline" }
      discard_detail { "1 dia útil" }
    end
  end
end
