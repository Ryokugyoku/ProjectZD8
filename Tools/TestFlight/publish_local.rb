# frozen_string_literal: true

require "optparse"
require "tmpdir"
require_relative "../../.github/app_store_connect_client"
require_relative "../../.github/testflight_build_publisher"

# ローカルTestFlight配信で必要な設定値の読み込みと検証を担当します。
class LocalTestFlightConfig
  DEFAULT_ENV_FILE = File.expand_path("~/.config/projectzd8/testflight.env")
  REQUIRED_KEYS = %w[
    ASC_API_KEY_ID
    ASC_API_ISSUER_ID
    ASC_API_PRIVATE_KEY_PATH
    ASC_APP_ID
    ASC_BETA_GROUP_ID
  ].freeze

  attr_reader :api_key_id, :api_issuer_id, :api_private_key_path, :app_id, :beta_group_id

  def self.load(env_file: DEFAULT_ENV_FILE, env: ENV)
    values = parse_env_file(env_file)
    REQUIRED_KEYS.each do |key|
      override = env[key]
      values[key] = override unless override.nil? || override.empty?
    end

    missing = REQUIRED_KEYS.select { |key| values[key].to_s.strip.empty? }
    raise "必須設定が不足しています: #{missing.join(', ')}" unless missing.empty?

    key_path = File.expand_path(values.fetch("ASC_API_PRIVATE_KEY_PATH"))
    raise "App Store Connect API秘密鍵ファイルが見つかりません: #{key_path}" unless File.file?(key_path)

    new(
      api_key_id: values.fetch("ASC_API_KEY_ID"),
      api_issuer_id: values.fetch("ASC_API_ISSUER_ID"),
      api_private_key_path: key_path,
      app_id: values.fetch("ASC_APP_ID"),
      beta_group_id: values.fetch("ASC_BETA_GROUP_ID")
    )
  end

  def self.parse_env_file(env_file)
    return {} if env_file.nil? || !File.file?(env_file)

    File.readlines(env_file, chomp: true).each_with_object({}) do |raw_line, result|
      line = raw_line.strip
      next if line.empty? || line.start_with?("#")

      key, value = line.split("=", 2)
      next if key.nil? || value.nil?

      key = key.strip.sub(/\Aexport\s+/, "")
      next if key.empty?

      result[key] = strip_quotes(value.strip)
    end
  end

  def self.strip_quotes(value)
    return value[1..-2] if value.length >= 2 && value.start_with?('"') && value.end_with?('"')
    return value[1..-2] if value.length >= 2 && value.start_with?("'") && value.end_with?("'")

    value
  end

  private_class_method :parse_env_file, :strip_quotes

  def initialize(api_key_id:, api_issuer_id:, api_private_key_path:, app_id:, beta_group_id:)
    @api_key_id = api_key_id
    @api_issuer_id = api_issuer_id
    @api_private_key_path = api_private_key_path
    @app_id = app_id
    @beta_group_id = beta_group_id
  end
end

# GitHub Actionsの整数ビルド番号と衝突しないローカル配信用ビルド番号を採番します。
module LocalTestFlightBuildNumber
  VERSION_PATTERN = /\A\d+(?:\.\d+)*\z/

  module_function

  def next_build_number(existing_versions)
    parsed = Array(existing_versions).map { |version| parse_version(version) }.compact
    return "1.1" if parsed.empty?

    latest = parsed.max { |left, right| compare_tuples(left, right) }
    if latest.length == 1
      "#{latest[0]}.1"
    else
      updated = latest.dup
      updated[-1] += 1
      updated.join(".")
    end
  end

  def parse_version(version)
    text = version.to_s.strip
    return nil unless text.match?(VERSION_PATTERN)

    text.split(".").map(&:to_i)
  end

  def compare_tuples(left, right)
    max_length = [left.length, right.length].max
    max_length.times do |index|
      diff = (left[index] || 0) <=> (right[index] || 0)
      return diff unless diff.zero?
    end
    left.length <=> right.length
  end
end

# ローカルMacからiOSおよびnative macOSをArchive・Uploadし内部TestFlightへ配信します。
class LocalTestFlightPublisher
  REPO_ROOT = File.expand_path("../..", __dir__)
  DEFAULT_PROJECT_PATH = File.join(REPO_ROOT, "ProjectZD8.xcodeproj")
  DEFAULT_EXPORT_OPTIONS_PLIST = File.join(REPO_ROOT, ".github/ExportOptions-TestFlight.plist")
  SCHEME = "ProjectZD8"
  PLATFORMS = [
    { key: "iOS", destination: "generic/platform=iOS", archive_name: "ProjectZD8-iOS.xcarchive", export_dir: "ProjectZD8-iOS-Export" },
    { key: "macOS", destination: "generic/platform=macOS", archive_name: "ProjectZD8-macOS.xcarchive", export_dir: "ProjectZD8-macOS-Export" }
  ].freeze

  attr_reader :config

  def self.parse_options(argv)
    options = {
      build_number: nil,
      submit_external_review: false,
      env_file: LocalTestFlightConfig::DEFAULT_ENV_FILE,
      dry_run: false,
      skip_publish: false,
      git_ref: nil
    }

    parser = OptionParser.new do |opts|
      opts.banner = "Usage: ruby Tools/TestFlight/publish_local.rb [options]"
      opts.on("--build-number VERSION", "使用する CURRENT_PROJECT_VERSION を明示指定する") { |v| options[:build_number] = v }
      opts.on("--ref REF", "指定したGitコミット/ブランチ/タグを一時git worktreeでビルドする") { |v| options[:git_ref] = v }
      opts.on("--submit-external-review", "内部反映後に外部 TestFlight 審査へ提出する") { options[:submit_external_review] = true }
      opts.on("--env-file PATH", "設定ファイルのパス (既定: ~/.config/projectzd8/testflight.env)") { |v| options[:env_file] = v }
      opts.on("--dry-run", "外部コマンドやAPIを実行せず実行内容のみ表示する") { options[:dry_run] = true }
      opts.on("--skip-publish", "Archive / Upload のみ実行し内部グループ反映待機をスキップする") { options[:skip_publish] = true }
    end

    parser.parse!(argv)
    options
  end

  def initialize(
    config:,
    repo_root: REPO_ROOT,
    project_path: DEFAULT_PROJECT_PATH,
    export_options_plist: DEFAULT_EXPORT_OPTIONS_PLIST,
    client_factory: ->(cfg) { build_default_client(cfg) },
    publisher_factory: ->(client, cfg, build_number) { build_default_publisher(client, cfg, build_number) },
    runner: ->(cmd) { system(*cmd) },
    stdout: $stdout
  )
    @config = config
    @repo_root = repo_root
    @project_path = project_path
    @export_options_plist = export_options_plist
    @client_factory = client_factory
    @publisher_factory = publisher_factory
    @runner = runner
    @stdout = stdout
  end

  def run(build_number: nil, submit_external_review: false, dry_run: false, skip_publish: false, git_ref: nil)
    resolved_build_number = resolve_build_number(build_number, dry_run: dry_run)
    @stdout.puts "対象ビルド番号: #{resolved_build_number}"

    normalized_ref = git_ref.to_s.strip
    normalized_ref = nil if normalized_ref.empty?

    Dir.mktmpdir("projectzd8-testflight-") do |tmp_dir|
      if dry_run
        print_dry_run(tmp_dir: tmp_dir, build_number: resolved_build_number, git_ref: normalized_ref, submit_external_review: submit_external_review, skip_publish: skip_publish)
        return resolved_build_number
      end

      execute_with_optional_worktree(tmp_dir: tmp_dir, build_number: resolved_build_number, git_ref: normalized_ref)
    end

    return resolved_build_number if skip_publish

    client = @client_factory.call(@config)
    publisher = @publisher_factory.call(client, @config, resolved_build_number)
    publisher.publish(submit_external_review: submit_external_review)
    resolved_build_number
  end

  def build_commands(tmp_dir:, build_number:, project_path: @project_path, export_options_plist: @export_options_plist)
    derived_data_path = File.join(tmp_dir, "DerivedData")
    source_packages_path = File.join(tmp_dir, "SourcePackages")
    PLATFORMS.flat_map do |platform|
      archive_path = File.join(tmp_dir, platform.fetch(:archive_name))
      export_path = File.join(tmp_dir, platform.fetch(:export_dir))
      [
        archive_command(
          destination: platform.fetch(:destination),
          archive_path: archive_path,
          build_number: build_number,
          project_path: project_path,
          derived_data_path: derived_data_path,
          source_packages_path: source_packages_path
        ),
        export_command(archive_path: archive_path, export_path: export_path, export_options_plist: export_options_plist)
      ]
    end
  end

  private

  def print_dry_run(tmp_dir:, build_number:, git_ref:, submit_external_review:, skip_publish:)
    project_path, export_options_plist, worktree_path = resolve_build_paths(tmp_dir: tmp_dir, git_ref: git_ref)
    @stdout.puts "[dry-run] #{worktree_add_command(worktree_path, git_ref).join(' ')}" if worktree_path
    commands = build_commands(tmp_dir: tmp_dir, build_number: build_number, project_path: project_path, export_options_plist: export_options_plist)
    commands.each { |cmd| @stdout.puts "[dry-run] #{cmd.join(' ')}" }
    @stdout.puts "[dry-run] #{worktree_remove_command(worktree_path).join(' ')}" if worktree_path
    @stdout.puts "[dry-run] publish(submit_external_review: #{submit_external_review})" unless skip_publish
  end

  def execute_with_optional_worktree(tmp_dir:, build_number:, git_ref:)
    project_path, export_options_plist, worktree_path = resolve_build_paths(tmp_dir: tmp_dir, git_ref: git_ref)
    worktree_created = false
    if worktree_path
      execute_commands([worktree_add_command(worktree_path, git_ref)])
      worktree_created = true
    end

    commands = build_commands(tmp_dir: tmp_dir, build_number: build_number, project_path: project_path, export_options_plist: export_options_plist)
    execute_commands(commands)
  ensure
    if worktree_created
      remove_cmd = worktree_remove_command(worktree_path)
      @stdout.puts "実行: #{remove_cmd.join(' ')}"
      @runner.call(remove_cmd)
    end
  end

  def resolve_build_paths(tmp_dir:, git_ref:)
    return [@project_path, @export_options_plist, nil] if git_ref.nil?

    worktree_path = File.join(tmp_dir, "worktree")
    [
      File.join(worktree_path, "ProjectZD8.xcodeproj"),
      File.join(worktree_path, ".github/ExportOptions-TestFlight.plist"),
      worktree_path
    ]
  end

  def worktree_add_command(worktree_path, git_ref)
    ["git", "-C", @repo_root, "worktree", "add", "--detach", worktree_path, git_ref]
  end

  def worktree_remove_command(worktree_path)
    ["git", "-C", @repo_root, "worktree", "remove", "--force", worktree_path]
  end

  def resolve_build_number(explicit_build_number, dry_run:)
    unless explicit_build_number.nil? || explicit_build_number.to_s.strip.empty?
      return explicit_build_number.to_s.strip
    end
    return "DRY_RUN_AUTO" if dry_run

    client = @client_factory.call(@config)
    response = client.get(
      "/v1/builds",
      query: { "filter[app]" => @config.app_id, "limit" => "50" }
    )
    versions = Array(response["data"]).map { |build| build.dig("attributes", "version") }.compact
    LocalTestFlightBuildNumber.next_build_number(versions)
  end

  def execute_commands(commands)
    commands.each do |cmd|
      @stdout.puts "実行: #{cmd.join(' ')}"
      succeeded = @runner.call(cmd)
      raise "コマンド実行に失敗しました: #{cmd.join(' ')}" unless succeeded
    end
  end

  def archive_command(destination:, archive_path:, build_number:, project_path: @project_path, derived_data_path:, source_packages_path:)
    [
      "xcodebuild", "archive",
      "-project", project_path,
      "-scheme", SCHEME,
      "-configuration", "Release",
      "-destination", destination,
      "-archivePath", archive_path,
      "-derivedDataPath", derived_data_path,
      "-clonedSourcePackagesDirPath", source_packages_path,
      *auth_arguments,
      "CURRENT_PROJECT_VERSION=#{build_number}"
    ]
  end

  def export_command(archive_path:, export_path:, export_options_plist: @export_options_plist)
    [
      "xcodebuild", "-exportArchive",
      "-archivePath", archive_path,
      "-exportPath", export_path,
      "-exportOptionsPlist", export_options_plist,
      *auth_arguments
    ]
  end

  def auth_arguments
    [
      "-allowProvisioningUpdates",
      "-authenticationKeyPath", @config.api_private_key_path,
      "-authenticationKeyID", @config.api_key_id,
      "-authenticationKeyIssuerID", @config.api_issuer_id
    ]
  end

  def build_default_client(cfg)
    AppStoreConnectClient.new(
      key_id: cfg.api_key_id,
      issuer_id: cfg.api_issuer_id,
      private_key_path: cfg.api_private_key_path
    )
  end

  def build_default_publisher(client, cfg, build_number)
    TestFlightBuildPublisher.new(
      client: client,
      app_id: cfg.app_id,
      beta_group_id: cfg.beta_group_id,
      build_number: build_number
    )
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    options = LocalTestFlightPublisher.parse_options(ARGV.dup)
    config = LocalTestFlightConfig.load(env_file: options[:env_file])
    LocalTestFlightPublisher.new(config: config).run(
      build_number: options[:build_number],
      submit_external_review: options[:submit_external_review],
      dry_run: options[:dry_run],
      skip_publish: options[:skip_publish],
      git_ref: options[:git_ref]
    )
  rescue StandardError => error
    abort error.message
  end
end
