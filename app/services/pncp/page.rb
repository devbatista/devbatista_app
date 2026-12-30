module Pncp
  # Uma página da consulta: as contratações e o total de páginas e registros.
  Page = Data.define(:number, :items, :total_pages, :total_records)
end
