require "time"

BACKOFF = [60, 180].freeze
MAX_RETRY_AFTER = 600
DOWNLOAD = Regexp.union(
  /Could not (?:GET|HEAD|get resource)|(?:Could not|Cannot|Failed to) download/i,
  %r{Downloading (?:dependency )?https?:|trying to (?:find|download) package|https?://pub\.dev/}i
)
TRANSIENT = Regexp.union(
  %r{(?:status code|HTTP error|HTTP response code:|HTTP/\S+)\s+(?:429|5\d\d)\b}i,
  /(?:connect(?:ion)?|read) timed out|connection (?:reset|refused)/i,
  /temporary failure in name resolution|socket error|SocketTimeoutException|UnknownHostException/i
)

def retry_after(value)
  return value.to_i if value.match?(/\A\d+\z/)

  (Time.httpdate(value) - Time.now).ceil
rescue ArgumentError
  0
end

def run(command)
  downloading = false
  transient = false
  minimum_wait = 0
  IO.popen(command, err: [:child, :out]) do |output|
    output.each_line do |line|
      print line
      if line.start_with?("FAILURE:", "> Task ")
        downloading = false
        transient = false
        minimum_wait = 0
      end
      downloading ||= DOWNLOAD.match?(line)
      transient ||= downloading && TRANSIENT.match?(line)
      if (header = line.match(/\bRetry-After:\s*(.+)/i))
        minimum_wait = [minimum_wait, retry_after(header[1].strip)].max
      end
    end
  end
  [Process.last_status, transient, minimum_wait]
end

$stdout.sync = true
BACKOFF.each_with_index do |base, index|
  status, transient, minimum_wait = run(ARGV)
  exit(128 + status.termsig) if status.signaled?
  exit status.exitstatus if status.success? || !transient || minimum_wait > MAX_RETRY_AFTER

  delay = [base, minimum_wait].max + rand(0..15)
  warn "::warning::Dependency download failed. Retry #{index + 1}/#{BACKOFF.size} in #{delay}s."
  sleep delay
end
exec(*ARGV)
