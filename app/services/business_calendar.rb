# Dias úteis no Brasil: segunda a sexta, menos os feriados nacionais. Carnaval (segunda e terça) e
# Corpus Christi são ponto facultativo, mas o serviço público quase sempre para; contam como
# feriado, o que deixa os prazos do Radar de licitações mais conservadores. Feriados estaduais e
# municipais ficam de fora.
#
#   BusinessCalendar.business_day?(Date.new(2026, 12, 25))                       # => false
#   BusinessCalendar.business_days_after(Date.new(2026, 12, 28), Date.new(2026, 12, 30)) # => 2
module BusinessCalendar
  FIXED = [ [ 1, 1 ], [ 4, 21 ], [ 5, 1 ], [ 9, 7 ], [ 10, 12 ], [ 11, 2 ], [ 11, 15 ], [ 11, 20 ], [ 12, 25 ] ].freeze
  # Distância da Páscoa: segunda e terça de Carnaval, Sexta-feira Santa e Corpus Christi.
  EASTER_OFFSETS = [ -48, -47, -2, 60 ].freeze

  module_function

  def holidays(year)
    @holidays ||= {}
    @holidays[year] ||= (FIXED.map { |month, day| Date.new(year, month, day) } + EASTER_OFFSETS.map { |offset| easter(year) + offset }).to_set
  end

  def holiday?(date)
    holidays(date.year).include?(date)
  end

  def business_day?(date)
    !date.saturday? && !date.sunday? && !holiday?(date)
  end

  # Dias úteis depois de `from` até `to`, incluindo `to`.
  def business_days_after(from, to)
    return 0 if to <= from

    ((from + 1)..to).count { |date| business_day?(date) }
  end

  # Domingo de Páscoa (algoritmo de Meeus/Jones/Butcher, calendário gregoriano).
  def easter(year)
    a = year % 19
    b, c = year.divmod(100)
    d, e = b.divmod(4)
    g = (8 * b + 13) / 25
    h = (19 * a + b - d - g + 15) % 30
    i, k = c.divmod(4)
    l = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 19 * l) / 433
    month = (h + l - 7 * m + 90) / 25
    day = (h + l - 7 * m + 33 * month + 19) % 32
    Date.new(year, month, day)
  end
end
