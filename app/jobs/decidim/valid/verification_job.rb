# frozen_string_literal: true

module Decidim
  module Valid
    class VerificationJob < ApplicationJob
      queue_as :default

      def perform(oauth_data)
        oauth_data = Authentication.payload(oauth_data)
        user = Decidim::User.find(oauth_data[:user_id])
        user.with_lock do
          handler = retrieve_handler(oauth_data)
          unless handler.valid_authentication?
            verification_failed(user, handler)
            next
          end

          authorization = Decidim::Authorization.find_by(user:, name: "valid", unique_id: handler.unique_id)
          next if authorization&.granted? && !authorization.expired?

          Decidim::Verifications::AuthorizeUser.call(handler, user.organization) do
            on(:ok) do
              Rails.logger.info("User #{user.id} verified successfully with VÀLid.")
              notify_user(user, :ok, handler)
            end

            on(:invalid) { verification_failed(user, handler) }
            on(:transferred) { notify_user(user, :ok, handler) }
          end
        end
      end

      #-----------------------------------------------------------
      private

      #-----------------------------------------------------------

      # Retrieves handler from Verification workflows registry.
      def retrieve_handler(oauth_data)
        Decidim::AuthorizationHandler.handler_for("valid", oauth_data:)
      end

      def verification_failed(user, handler)
        Rails.logger.error("Could not verify user #{user.id} with VÀLid: #{handler.errors.full_messages.join(", ")}")
        notify_user(user, :invalid, handler)
      end

      def notify_user(user, status, handler)
        notification_class = status == :ok ? Decidim::IdcatMobil::VerificationSuccessNotification : Decidim::IdcatMobil::VerificationInvalidNotification
        Decidim::EventsManager.publish(
          event: "decidim.verifications.idcat_mobil.#{status}",
          event_class: notification_class,
          resource: user,
          affected_users: [user],
          extra: {
            status:,
            errors: handler.errors.full_messages
          }
        )
      end
    end
  end
end
