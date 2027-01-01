# frozen_string_literal: true

require_relative "version"
require_relative "exceptions"
require_relative "configuration"

module ApiAdaptor
  # Builds the User-Agent header: the application's name, version and
  # contact, then any products a client names, then api_adaptor itself.
  # This follows the form public APIs such as Wikimedia's ask for:
  #
  #   BookEnricher/1.4.0 (books@example.org) wikidata_adaptor/2.0.1 api_adaptor/2.2.0
  #
  # A detail that is unset is left out, and the first time that happens
  # api_adaptor warns on stderr, naming the unset variables. (Two threads
  # that race to be first may both warn.) With
  # {Configuration#strict_user_agent} set, it raises instead.
  #
  # @see Configuration
  # @see https://meta.wikimedia.org/wiki/User-Agent_policy Wikimedia's User-Agent policy
  module UserAgent
    # The environment variable behind each application detail.
    VARIABLES = { app_name: "APP_NAME", app_version: "APP_VERSION", app_contact: "APP_CONTACT" }.freeze

    @warned = false

    # The User-Agent header value.
    #
    # @param products [Array<String>, String, nil] Products to name after
    #   the application, such as "wikidata_adaptor/2.0.1", nearest the
    #   application first
    # @param configuration [Configuration] Where the application details come from
    # @return [String]
    # @raise [UserAgentIncomplete] If a detail is unset and
    #   {Configuration#strict_user_agent} is set
    #
    # @example
    #   ApiAdaptor::UserAgent.build(["wikidata_adaptor/2.0.1"])
    #   # => "BookEnricher/1.4.0 (books@example.org) wikidata_adaptor/2.0.1 api_adaptor/2.2.0"
    def self.build(products = nil, configuration = ApiAdaptor.configuration)
      check(configuration)
      name = configuration.app_name
      contact = configuration.app_contact && "(#{configuration.app_contact})"
      library = [*products, "api_adaptor/#{VERSION}"]
      return [*library, contact].compact.join(" ") unless name

      [[name, configuration.app_version].compact.join("/"), contact, *library].compact.join(" ")
    end

    # Lets the warning about unset details appear again.
    #
    # @api private
    # @return [void]
    def self.reset_warning
      @warned = false
    end

    # @api private
    def self.check(configuration)
      missing = VARIABLES.reject { |detail, _variable| configuration.public_send(detail) }.values
      return if missing.empty?

      message = "User-Agent leaves out #{missing.join(", ")}: set them in the environment or with ApiAdaptor.configure"
      raise UserAgentIncomplete, message if configuration.strict_user_agent

      warn_once(message)
    end

    # @api private
    def self.warn_once(message)
      return if @warned

      @warned = true
      Kernel.warn("api_adaptor: #{message}")
    end
    private_class_method :check, :warn_once
  end
end
