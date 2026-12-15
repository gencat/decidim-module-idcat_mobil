# frozen_string_literal: true

module Decidim
  module Valid
    class IdentityLinkMailer < Decidim::ApplicationMailer
      def link(user, token)
        with_user(user) do
          @organization = user.organization
          @link_url = Decidim::Core::Engine.routes.url_helpers.valid_identity_link_url(
            host: @organization.host, protocol: Decidim.force_ssl ? "https" : "http", token:
          )
          mail(to: user.email, subject: I18n.t("decidim.valid.linking.email_subject"))
        end
      end
    end
  end
end
