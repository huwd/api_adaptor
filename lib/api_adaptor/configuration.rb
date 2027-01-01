# frozen_string_literal: true

# Application-wide settings: ApiAdaptor.configure and its Configuration.
module ApiAdaptor
  # Details of the application using api_adaptor, which every request
  # sends in its User-Agent header so API providers can tell who is
  # calling and how to reach them.
  #
  # Set each detail in code with {ApiAdaptor.configure}, or in the
  # environment as APP_NAME, APP_VERSION and APP_CONTACT. A value set in
  # code wins over the environment. A blank value counts as unset.
  #
  # These belong to the application, not to a gem built on api_adaptor:
  # such a gem names itself with {Base.user_agent_product} instead.
  #
  # @example
  #   ApiAdaptor.configure do |config|
  #     config.app_name = "BookEnricher"
  #     config.app_version = "1.4.0"
  #     config.app_contact = "https://example.org/book-enricher"
  #   end
  #
  # @see UserAgent
  class Configuration
    # @return [String, nil] The application's name, set in code
    attr_writer :app_name

    # @return [String, nil] The application's version, set in code
    attr_writer :app_version

    # @return [String, nil] An email address or URL for the application, set in code
    attr_writer :app_contact

    # Whether a request with any application detail unset raises
    # {UserAgentIncomplete} instead of warning once and leaving the
    # detail out of the header.
    #
    # @return [Boolean] (default: false)
    attr_accessor :strict_user_agent

    # Creates a configuration with nothing set in code.
    def initialize
      @strict_user_agent = false
    end

    # The application's name, from code or else APP_NAME.
    #
    # @return [String, nil] nil when neither is set
    def app_name
      detail(@app_name, "APP_NAME")
    end

    # The application's version, from code or else APP_VERSION.
    #
    # @return [String, nil] nil when neither is set
    def app_version
      detail(@app_version, "APP_VERSION")
    end

    # An email address or URL for the application, from code or else
    # APP_CONTACT.
    #
    # @return [String, nil] nil when neither is set
    def app_contact
      detail(@app_contact, "APP_CONTACT")
    end

    private

    def detail(value, variable)
      [value, ENV.fetch(variable, nil)].map { |candidate| candidate.to_s.strip }.find { |candidate| !candidate.empty? }
    end
  end

  # The configuration requests use.
  #
  # @return [Configuration]
  def self.configuration
    @configuration ||= Configuration.new
  end

  # Sets the application details that the User-Agent header sends.
  #
  # @yieldparam config [Configuration]
  # @return [Configuration]
  #
  # @example
  #   ApiAdaptor.configure do |config|
  #     config.app_name = "BookEnricher"
  #     config.app_version = BookEnricher::VERSION
  #     config.app_contact = "books@example.org"
  #   end
  def self.configure
    yield configuration
    configuration
  end

  # Discards everything set with {.configure}, and lets the warning about
  # unset details appear again. Meant for test suites.
  #
  # @return [Configuration] The new, empty configuration
  def self.reset_configuration!
    UserAgent.reset_warning
    @configuration = nil
    configuration
  end
end
