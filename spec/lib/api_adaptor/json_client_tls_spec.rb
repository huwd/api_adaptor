# frozen_string_literal: true

require "spec_helper"
require "openssl"
require "socket"
require "tempfile"

# The other TLS specs check the options JsonClient passes to rest-client.
# These check that the options work, against a real TLS handshake with a
# local server whose certificate no system trust store knows.
RSpec.describe ApiAdaptor::JsonClient do
  describe "TLS against a real HTTPS server" do
    # WebMock answers requests before any TLS handshake, so it is disabled
    # here; only connections to this spec's own server are made.
    around do |example|
      WebMock.disable!
      example.run
    ensure
      WebMock.enable!
    end

    let(:key) { OpenSSL::PKey::EC.generate("prime256v1") }
    let(:certificate) { self_signed_certificate(key) }
    let(:ca_file) do
      Tempfile.new(["api_adaptor_test_ca", ".pem"]).tap do |file|
        file.write(certificate.to_pem)
        file.flush
      end
    end
    let(:log) { StringIO.new }

    after { ca_file.close! }

    def self_signed_certificate(key)
      OpenSSL::X509::Certificate.new.tap do |cert|
        cert.version = 2
        cert.serial = 1
        cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=localhost")
        cert.public_key = key
        valid_for_an_hour(cert)
        add_extensions(cert)
        cert.sign(key, OpenSSL::Digest.new("SHA256"))
      end
    end

    def valid_for_an_hour(cert)
      cert.not_before = Time.now - 60
      cert.not_after = Time.now + 3600
    end

    def add_extensions(cert)
      extensions = OpenSSL::X509::ExtensionFactory.new(cert, cert)
      cert.add_extension(extensions.create_extension("basicConstraints", "CA:TRUE", true))
      cert.add_extension(extensions.create_extension("subjectAltName", "DNS:localhost,IP:127.0.0.1"))
    end

    # Answers one HTTPS request with a small JSON body, then closes.
    # Returns the URL to request and the server's thread.
    def serve_https
      tcp = TCPServer.new("127.0.0.1", 0)
      context = OpenSSL::SSL::SSLContext.new
      context.add_certificate(certificate, key)
      server = OpenSSL::SSL::SSLServer.new(tcp, context)
      thread = Thread.new { answer_once(server) }
      ["https://127.0.0.1:#{tcp.addr[1]}/thing.json", thread]
    end

    def answer_once(server)
      conn = server.accept
      nil while (line = conn.gets) && line != "\r\n"
      conn.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 11\r\n" \
                 "Connection: close\r\n\r\n{\"ok\":true}")
    rescue OpenSSL::SSL::SSLError, IOError, SystemCallError
      nil # the client refused the certificate
    ensure
      conn&.close
      server.close
    end

    def get(client)
      url, thread = serve_https
      client.get_json(url)
    ensure
      thread&.join(5)
    end

    it "refuses a certificate it cannot verify, by default" do
      client = described_class.new(logger: Logger.new(log))
      expect { get(client) }.to raise_error(ApiAdaptor::SSLVerificationError, /certificate verify failed/)
    end

    it "accepts the certificate when ssl_ca_file names its issuer" do
      client = described_class.new(ssl_ca_file: ca_file.path)
      expect(get(client)["ok"]).to be(true)
    end

    it "accepts any certificate with verify_ssl: false, and logs a warning", :aggregate_failures do
      client = described_class.new(verify_ssl: false, logger: Logger.new(log))
      expect(get(client)["ok"]).to be(true)
      expect(log.string).to include("tls_verification_disabled")
    end
  end
end
