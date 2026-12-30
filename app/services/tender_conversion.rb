# "Virar oportunidade" do Radar de licitações (docs/specs/radar-licitacoes): cria a oportunidade no
# Comercial a partir da dispensa e deixa as duas ligadas. Nunca roda sozinho: só pelo botão, com
# confirmação.
#
#   result = TenderConversion.new(tender, user: current_user, create_company: policy(Company).create?).call
#   result.opportunity   # a criada, ou a que já existia (clique duplo)
#   result.error         # nil, ou o motivo em português
#
# - Clique duplo não duplica: a licitação é travada (lock) e, se já tem oportunidade, devolve a mesma.
#   O índice único em tenders.opportunity_id garante no banco.
# - O Comercial exige empresa: o órgão é achado pelo CNPJ ou cadastrado como Prospect, com a razão
#   social, o município e a UF. Lead não é necessário.
# - A oportunidade nasce na etapa Proposta, com o valor estimado (não informado vira 0, como no
#   Comercial), o próximo passo "Enviar proposta" no encerramento das propostas e, nas observações,
#   o órgão, o objeto, a nota e o link do edital no PNCP.
class TenderConversion
  Result = Data.define(:opportunity, :company, :created, :error) do
    def success? = error.nil?
  end

  CLOSE_AFTER_DEADLINE = 30.days

  def initialize(tender, user:, create_company: true, now: Time.current)
    @tender = tender
    @user = user
    @create_company = create_company
    @now = now
  end

  def call
    Tender.transaction do
      @tender.lock!
      return Result.new(opportunity: @tender.opportunity, company: @tender.opportunity.company, created: false, error: nil) if @tender.opportunity
      return failure("Uma dispensa descartada não vira oportunidade. Reabra antes.") if @tender.status_discarded?

      company = find_company || create_company
      return company if company.is_a?(Result)

      opportunity = Opportunity.create!(opportunity_attributes(company))
      @tender.update!(status: "converted", opportunity: opportunity, converted_at: @now)
      Result.new(opportunity: opportunity, company: company, created: true, error: nil)
    end
  rescue ActiveRecord::RecordInvalid => e
    failure("Não foi possível criar a oportunidade: #{e.record.errors.full_messages.to_sentence}")
  end

  private

  def find_company
    @tender.agency_cnpj.present? ? Company.find_by(cnpj: @tender.agency_cnpj.gsub(/\D/, "")) : nil
  end

  def create_company
    return failure("O órgão não tem CNPJ na publicação. Cadastre a empresa no Comercial e crie a oportunidade por lá.") if @tender.agency_cnpj.blank?
    return failure("O órgão (CNPJ #{CnpjValidator.format(@tender.agency_cnpj)}) ainda não é uma empresa cadastrada, e o seu perfil não cadastra empresas.") unless @create_company

    name = @tender.agency_name.presence || "Órgão #{CnpjValidator.format(@tender.agency_cnpj)}"
    Company.create!(legal_name: name, trade_name: name, cnpj: @tender.agency_cnpj, status: "prospect", city: @tender.city, state: @tender.state,
                    notes: "Órgão público cadastrado pelo Radar de licitações (dispensa #{@tender.pncp_control_number}).")
  end

  def opportunity_attributes(company)
    close_at = @tender.proposals_close_at
    {
      title: "Dispensa · #{@tender.subject.squish.truncate(90)}",
      company: company,
      user: @user,
      stage: "proposal",
      estimated_value_cents: @tender.estimated_value_cents || 0,
      expected_close_on: close_at ? close_at.to_date + CLOSE_AFTER_DEADLINE : @now.to_date + CLOSE_AFTER_DEADLINE,
      next_step: close_at ? "Enviar proposta da dispensa (encerra #{I18n.l(close_at, format: '%d/%m/%Y às %H:%M')})" : "Enviar proposta da dispensa",
      next_step_on: close_at,
      notes: notes
    }
  end

  def notes
    [
      "Dispensa do PNCP, vinda do Radar de licitações.",
      "Órgão: #{[ @tender.agency_name, @tender.unit_name ].compact.join(' · ')}#{" (#{@tender.location})" if @tender.location}",
      "Objeto: #{@tender.subject.squish}",
      ("Encerramento das propostas: #{I18n.l(@tender.proposals_close_at, format: '%d/%m/%Y %H:%M')}" if @tender.proposals_close_at),
      "Valor estimado: #{@tender.estimated_value_cents ? ActiveSupport::NumberHelper.number_to_currency(@tender.estimated_value_cents / 100.0, unit: 'R$', format: '%u %n', separator: ',', delimiter: '.') : 'não informado'}",
      ("Nota da IA: #{@tender.score}/100" if @tender.scored?),
      ("Edital: #{@tender.pncp_url}" if @tender.pncp_url),
      "Atestado e documentos exigidos só se confirmam no edital."
    ].compact.join("\n")
  end

  # As saídas com erro acontecem antes de gravar qualquer coisa (só o lock), então o return dentro da
  # transação não deixa nada pela metade.
  def failure(message)
    Result.new(opportunity: nil, company: nil, created: false, error: message)
  end
end
