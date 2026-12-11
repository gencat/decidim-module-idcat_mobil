# frozen_string_literal: true

require "rails"
require "decidim/core"
require "omniauth/idcat_mobil"

module Decidim
  module IdcatMobil
    # This is the engine that runs on the public interface of idcat_mobil.
    class Engine < ::Rails::Engine
      isolate_namespace Decidim::IdcatMobil

      routes do
        # Add engine routes here
        # resources :idcat_mobil
        # root to: "idcat_mobil#index"
      end

      # Since Decidim 0.31 OmniAuth providers are no longer read from secrets.yml,
      # they must be registered in `Decidim.omniauth_providers`. This registers
      # IdCat mòbil with defaults from ENV, unless the app already configured it.
      initializer "decidim_idcat_mobil.omniauth_provider", before: :load_config_initializers do
        Decidim.omniauth_providers[:idcat_mobil] ||= {
          enabled: ENV["IDCAT_MOBIL_CLIENT_ID"].present?,
          client_id: ENV.fetch("IDCAT_MOBIL_CLIENT_ID", nil),
          client_secret: ENV.fetch("IDCAT_MOBIL_CLIENT_SECRET", nil),
          site_url: ENV.fetch("IDCAT_MOBIL_SITE_URL", nil),
          icon_path: "media/images/idcat_mobil-icon.svg"
        }
      end

      initializer "decidim_valid.authorizations" do
        %w(decidim.user.omniauth_registration decidim.user.omniauth_login).each do |event_name|
          ActiveSupport::Notifications.subscribe event_name do |_name, data|
            Decidim::Valid::OnOmniauthRegistrationListener.on_omniauth_registration(data)
          end
        end
      end

      initializer "decidim_valid.authentication" do |app|
        require "decidim/valid/omniauth_registrations"
        require "decidim/valid/registration"
        require "decidim/valid/session_policy"
        require "decidim/valid/invitations"

        app.config.to_prepare do
          {
            Decidim::Devise::OmniauthRegistrationsController => Decidim::Valid::OmniauthRegistrations,
            Decidim::CreateOmniauthRegistration => Decidim::Valid::Registration,
            Decidim::Devise::InvitationsController => Decidim::Valid::Invitations,
            Decidim::User => Decidim::Valid::CertificateConfirmation
          }.each do |target, extension|
            target.prepend(extension) unless target < extension
          end
        end
        ::Devise::Controllers::SignInOut.prepend(Decidim::Valid::SignInProtection)
        OmniAuth::Strategies::IdCatMobil.prepend(Decidim::Valid::LinkingStrategy)

        Warden::Manager.after_set_user({}, :unshift) do |user, warden, options|
          Decidim::Valid::SessionPolicy.enforce!(user, warden, options)
        end

        Decidim::Core::Engine.routes.append do
          resource :valid_identity_link, path: "valid/identity_link",
                                         controller: "/decidim/valid/identity_links", only: [:new, :create, :show, :update] do
            get :authenticate
          end
        end

        app.config.filter_parameters += [:approval, :invitation_token, :token]
      end

      initializer "decidim_valid.linking_throttle", after: :load_config_initializers do
        require "rack/attack"

        Rack::Attack.throttle("valid identity linking by ip", limit: 5, period: 1.minute) do |request|
          request.ip if request.post? && request.path.end_with?("/valid/identity_link")
        end
      end

      initializer "decidim_idcat_mobil.webpacker.assets_path" do
        Decidim.register_assets_path File.expand_path("app/packs", root)
      end
    end
  end
end
