# frozen_string_literal: true

require "decidim/idcat_mobil/omniauth_setup"

OmniAuth.config.logger = Rails.logger

if Decidim.omniauth_providers[:idcat_mobil]
  Rails.application.config.middleware.use OmniAuth::Builder do
    provider(
      :idcat_mobil,
      setup: Decidim::IdcatMobil::OmniauthSetup,
      scope: :autenticacio_usuari
    )
  end
end
