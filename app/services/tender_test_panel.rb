# Painel do teste do Radar de licitações (docs/specs/radar-licitacoes): os números de um período,
# sem concluir nada. As dispensas contam pela data em que o radar as guardou pela primeira vez, uma
# vez cada; "lidas" é a soma das rodadas (a mesma dispensa aberta conta em cada rodada que a leu).
#
#   TenderTestPanel.new(Date.new(2026, 12, 1)..Date.new(2026, 12, 31)).numbers
class TenderTestPanel
  Numbers = Data.define(:runs, :problem_runs, :read, :keyword, :high_score, :would_bid, :would_bid_without_certificate, :min_score)

  def initialize(dates, min_score: Setting[:tender_min_score].to_i)
    @range = dates.first.in_time_zone(Tender::BRASILIA).beginning_of_day..dates.last.in_time_zone(Tender::BRASILIA).end_of_day
    @min_score = min_score
  end

  def numbers
    runs = TenderRun.finished.where(started_at: @range)
    tenders = Tender.where(created_at: @range)
    would_bid = tenders.where(would_bid: true)
    Numbers.new(
      runs: runs.count,
      problem_runs: runs.where(status: %w[incomplete failed]).count,
      read: runs.sum(:fetched_count),
      keyword: tenders.where("cardinality(tenders.matched_keywords) > 0").count,
      high_score: tenders.where(score: @min_score..).count,
      would_bid: would_bid.count,
      would_bid_without_certificate: would_bid.where(requires_certificate: "no").count,
      min_score: @min_score
    )
  end
end
