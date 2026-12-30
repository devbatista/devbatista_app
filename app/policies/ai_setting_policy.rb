# Provedor de IA (chave da Anthropic, modelo e preços): ver com leitura em Administração; trocar só
# com nível total, como as Configurações.
class AiSettingPolicy < ApplicationPolicy
  area "administracao"

  def update?
    user.can_manage?(area)
  end

  def destroy_api_key?
    update?
  end
end
