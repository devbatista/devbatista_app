# Turbo Stream do Radar de licitações: a lista e as descartadas se recarregam (refresh com morph) a
# cada página lida e no fim da rodada. Além do nome assinado do stream, exige ver a área do radar.
#
#   <%= turbo_stream_from :tender_radar, channel: TenderRadarStreamsChannel %>
class TenderRadarStreamsChannel < Turbo::StreamsChannel
  def subscribed
    return reject unless TenderPolicy.new(current_user, Tender).index?

    super
  end
end
