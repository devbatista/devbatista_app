# Radar de licitações. Ler a lista e o painel: leitura na área. Analisar, descartar, reabrir e
# "Virar oportunidade": escrita na área (o controller confere também a criação no Comercial).
class TenderPolicy < ApplicationPolicy
  area "licitacoes"

  def panel? = index?
  def discarded? = index?
  def discard? = update?
  def reopen? = update?
  def convert? = update?
end
