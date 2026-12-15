# frozen_string_literal: true

module Decidim
  module Valid
    class IdentityLinksController < ::DecidimController
      include Decidim::DeviseControllers

      protect_from_forgery with: :exception
      rescue_from AuthenticationError, with: :restart_linking
      before_action :prevent_link_caching

      def new; end

      def create
        email = params.require(:identity_link).permit(:email).fetch(:email).to_s.strip.downcase
        user = current_organization.users.find_by(email:, admin: true)
        if IdentityLink.eligible?(user)
          token = IdentityLink.issue!(user)
          IdentityLinkMailer.link(user, token).deliver_later if token
        end
        redirect_to decidim.new_valid_identity_link_path, notice: I18n.t("decidim.valid.linking.sent")
      end

      def show
        @token = params[:token]
        raise AuthenticationError, "restart" unless IdentityLink.mailbox_user(@token, current_organization)
      end

      def update
        session[IdentityLink::SESSION_KEY] = IdentityLink.approve!(params[:token], current_organization)
        redirect_to decidim.authenticate_valid_identity_link_path
      end

      def authenticate
        pending = session[IdentityLink::SESSION_KEY]
        unless pending.is_a?(Hash) && pending["organization_id"] == current_organization.id &&
               Authentication.fresh?(pending["approved_at"])
          raise AuthenticationError, "restart"
        end
      end

      private

      def prevent_link_caching
        response.headers["Cache-Control"] = "no-store"
        response.headers["Referrer-Policy"] = "strict-origin"
      end

      def restart_linking(error)
        session.delete(IdentityLink::SESSION_KEY)
        Rails.logger.warn("VÀLid identity linking rejected: #{error.message}")
        redirect_to decidim.new_valid_identity_link_path, alert: I18n.t("decidim.valid.errors.#{error.message}")
      end
    end
  end
end
