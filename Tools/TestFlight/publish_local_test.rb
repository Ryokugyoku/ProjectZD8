# frozen_string_literal: true

require "minitest/autorun"
require "stringio"
require "tmpdir"
require_relative "publish_local"

class LocalTestFlightConfigTest < Minitest::Test
  def test_load_reads_env_file_with_comments_quotes_and_export
    Dir.mktmpdir do |dir|
      key_path = create_dummy_key(dir)
      env_path = File.join(dir, "testflight.env")
      File.write(env_path, <<~ENV)
        # コメント行

        export ASC_API_KEY_ID="KEY123"
        ASC_API_ISSUER_ID='ISSUER-456'
        ASC_API_PRIVATE_KEY_PATH=#{key_path}
        ASC_APP_ID=6794738083
        ASC_BETA_GROUP_ID=group-id
      ENV

      config = LocalTestFlightConfig.load(env_file: env_path, env: {})

      assert_equal "KEY123", config.api_key_id
      assert_equal "ISSUER-456", config.api_issuer_id
      assert_equal key_path, config.api_private_key_path
      assert_equal "6794738083", config.app_id
      assert_equal "group-id", config.beta_group_id
    end
  end

  def test_load_allows_environment_variables_to_override_env_file
    Dir.mktmpdir do |dir|
      key_path = create_dummy_key(dir)
      env_path = File.join(dir, "testflight.env")
      File.write(env_path, <<~ENV)
        ASC_API_KEY_ID=FILE_KEY
        ASC_API_ISSUER_ID=FILE_ISSUER
        ASC_API_PRIVATE_KEY_PATH=#{key_path}
        ASC_APP_ID=FILE_APP
        ASC_BETA_GROUP_ID=FILE_GROUP
      ENV

      config = LocalTestFlightConfig.load(
        env_file: env_path,
        env: { "ASC_API_KEY_ID" => "ENV_KEY", "ASC_APP_ID" => "" }
      )

      assert_equal "ENV_KEY", config.api_key_id
      assert_equal "FILE_APP", config.app_id
    end
  end

  def test_load_raises_when_required_keys_are_missing
    error = assert_raises(RuntimeError) do
      LocalTestFlightConfig.load(env_file: nil, env: { "ASC_API_KEY_ID" => "ONLY_KEY" })
    end

    assert_includes error.message, "ASC_API_ISSUER_ID"
    assert_includes error.message, "ASC_API_PRIVATE_KEY_PATH"
    assert_includes error.message, "ASC_APP_ID"
    assert_includes error.message, "ASC_BETA_GROUP_ID"
  end

  def test_load_raises_when_private_key_file_does_not_exist
    env = {
      "ASC_API_KEY_ID" => "KEY123",
      "ASC_API_ISSUER_ID" => "ISSUER",
      "ASC_API_PRIVATE_KEY_PATH" => "/nonexistent/AuthKey_KEY123.p8",
      "ASC_APP_ID" => "6794738083",
      "ASC_BETA_GROUP_ID" => "group-id"
    }

    error = assert_raises(RuntimeError) { LocalTestFlightConfig.load(env_file: nil, env: env) }

    assert_includes error.message, "秘密鍵ファイルが見つかりません"
  end

  private

  def create_dummy_key(dir)
    path = File.join(dir, "AuthKey_TEST.p8")
    File.write(path, "dummy")
    path
  end
end

class LocalTestFlightBuildNumberTest < Minitest::Test
  def test_next_build_number_returns_default_for_empty_list
    assert_equal "1.1", LocalTestFlightBuildNumber.next_build_number([])
  end

  def test_next_build_number_appends_minor_for_integer_versions
    assert_equal "48.1", LocalTestFlightBuildNumber.next_build_number(%w[47 48])
  end

  def test_next_build_number_increments_patch_for_dotted_versions
    assert_equal "48.3", LocalTestFlightBuildNumber.next_build_number(%w[48 48.1 48.2])
  end

  def test_next_build_number_compares_numerically_across_digits
    assert_equal "48.10", LocalTestFlightBuildNumber.next_build_number(%w[9 48 48.9])
  end

  def test_next_build_number_ignores_invalid_entries
    assert_equal "48.1", LocalTestFlightBuildNumber.next_build_number(["invalid", nil, "", "48a", "48"])
  end

  def test_next_build_number_returns_default_when_all_entries_invalid
    assert_equal "1.1", LocalTestFlightBuildNumber.next_build_number(["abc", nil])
  end
end

class LocalTestFlightPublisherTest < Minitest::Test
  def test_parse_options_reads_all_flags
    options = LocalTestFlightPublisher.parse_options(
      ["--build-number", "48.2", "--ref", "f1ce2bc2", "--submit-external-review", "--env-file", "/tmp/tf.env", "--dry-run", "--skip-publish"]
    )

    assert_equal "48.2", options[:build_number]
    assert_equal "f1ce2bc2", options[:git_ref]
    assert_equal true, options[:submit_external_review]
    assert_equal "/tmp/tf.env", options[:env_file]
    assert_equal true, options[:dry_run]
    assert_equal true, options[:skip_publish]
  end

  def test_dry_run_with_git_ref_prints_worktree_commands_without_running
    output = StringIO.new
    executed = []

    publisher = LocalTestFlightPublisher.new(
      config: sample_config,
      repo_root: "/repo/root",
      runner: ->(cmd) { executed << cmd; true },
      stdout: output
    )

    result = publisher.run(dry_run: true, git_ref: "f1ce2bc2")

    assert_equal "DRY_RUN_AUTO", result
    assert_empty executed
    assert_includes output.string, "[dry-run] git -C /repo/root worktree add --detach"
    assert_includes output.string, "worktree/ProjectZD8.xcodeproj"
    assert_includes output.string, "worktree/.github/ExportOptions-TestFlight.plist"
    assert_includes output.string, "[dry-run] git -C /repo/root worktree remove --force"
  end

  def test_run_with_git_ref_wraps_xcodebuild_in_worktree_lifecycle
    executed = []

    publisher = LocalTestFlightPublisher.new(
      config: sample_config,
      repo_root: "/repo/root",
      runner: ->(cmd) { executed << cmd; true },
      stdout: StringIO.new
    )

    result = publisher.run(build_number: "48.1", skip_publish: true, git_ref: "f1ce2bc2")

    assert_equal "48.1", result
    assert_equal 6, executed.length
    assert_equal %w[git -C /repo/root worktree add --detach], executed[0][0..5]
    assert_equal "f1ce2bc2", executed[0].last
    assert_includes executed[1][3], "/worktree/ProjectZD8.xcodeproj"
    assert_includes executed[2][7], "/worktree/.github/ExportOptions-TestFlight.plist"
    assert_equal %w[git -C /repo/root worktree remove --force], executed[5][0..5]
  end

  def test_run_with_git_ref_removes_worktree_even_when_xcodebuild_fails
    executed = []

    publisher = LocalTestFlightPublisher.new(
      config: sample_config,
      repo_root: "/repo/root",
      runner: lambda do |cmd|
        executed << cmd
        executed.length != 3
      end,
      stdout: StringIO.new
    )

    error = assert_raises(RuntimeError) do
      publisher.run(build_number: "48.1", skip_publish: true, git_ref: "f1ce2bc2")
    end

    assert_includes error.message, "コマンド実行に失敗しました"
    assert_equal 4, executed.length
    assert_equal %w[git -C /repo/root worktree remove --force], executed.last[0..5]
  end

  def test_dry_run_prints_commands_without_running_commands_or_api
    output = StringIO.new
    executed = []
    client_called = false

    publisher = LocalTestFlightPublisher.new(
      config: sample_config,
      client_factory: ->(_cfg) { client_called = true; raise "should not be called" },
      publisher_factory: ->(_c, _cfg, _b) { raise "should not be called" },
      runner: ->(cmd) { executed << cmd; true },
      stdout: output
    )

    result = publisher.run(dry_run: true, submit_external_review: true)

    assert_equal "DRY_RUN_AUTO", result
    assert_empty executed
    refute client_called
    assert_includes output.string, "[dry-run] xcodebuild archive"
    assert_includes output.string, "-derivedDataPath"
    assert_includes output.string, "-clonedSourcePackagesDirPath"
    assert_includes output.string, "generic/platform=iOS"
    assert_includes output.string, "generic/platform=macOS"
    assert_includes output.string, "[dry-run] xcodebuild -exportArchive"
    assert_includes output.string, "[dry-run] publish(submit_external_review: true)"
  end

  def test_run_with_explicit_build_number_skips_auto_numbering_and_publishes
    executed = []
    client = FakeASCClient.new(versions: %w[99])
    published_args = nil
    fake_publisher = Object.new
    fake_publisher.define_singleton_method(:publish) do |submit_external_review:|
      published_args = submit_external_review
    end

    publisher = LocalTestFlightPublisher.new(
      config: sample_config,
      client_factory: ->(_cfg) { client },
      publisher_factory: lambda do |_c, _cfg, build_number|
        assert_equal "49", build_number
        fake_publisher
      end,
      runner: ->(cmd) { executed << cmd; true },
      stdout: StringIO.new
    )

    result = publisher.run(build_number: "49", submit_external_review: false)

    assert_equal "49", result
    assert_empty client.get_calls
    assert_equal 4, executed.length
    assert_equal false, published_args
    assert_includes executed[0], "CURRENT_PROJECT_VERSION=49"
    assert_includes executed[0], "-derivedDataPath"
    assert_includes executed[0], "-clonedSourcePackagesDirPath"
    assert_includes executed[2], "CURRENT_PROJECT_VERSION=49"
  end

  def test_run_auto_numbers_from_api_and_supports_skip_publish
    client = FakeASCClient.new(versions: %w[47 48])
    executed = []

    publisher = LocalTestFlightPublisher.new(
      config: sample_config,
      client_factory: ->(_cfg) { client },
      publisher_factory: ->(_c, _cfg, _b) { raise "publish should be skipped" },
      runner: ->(cmd) { executed << cmd; true },
      stdout: StringIO.new
    )

    result = publisher.run(skip_publish: true)

    assert_equal "48.1", result
    assert_equal ["/v1/builds"], client.get_calls.map(&:first)
    assert_equal 4, executed.length
    assert_includes executed[0], "CURRENT_PROJECT_VERSION=48.1"
    assert_includes executed[2], "CURRENT_PROJECT_VERSION=48.1"
  end

  def test_run_raises_immediately_when_xcodebuild_fails
    executed = []

    publisher = LocalTestFlightPublisher.new(
      config: sample_config,
      client_factory: ->(_cfg) { raise "should not publish after failure" },
      publisher_factory: ->(_c, _cfg, _b) { raise "should not publish after failure" },
      runner: lambda do |cmd|
        executed << cmd
        executed.length < 2
      end,
      stdout: StringIO.new
    )

    error = assert_raises(RuntimeError) { publisher.run(build_number: "48.1") }

    assert_includes error.message, "コマンド実行に失敗しました"
    assert_equal 2, executed.length
  end

  private

  def sample_config
    LocalTestFlightConfig.new(
      api_key_id: "KEY123",
      api_issuer_id: "ISSUER-456",
      api_private_key_path: "/tmp/AuthKey_KEY123.p8",
      app_id: "6794738083",
      beta_group_id: "00981dce-c485-4ab8-9f4f-9b319301675f"
    )
  end
end

class FakeASCClient
  attr_reader :get_calls

  def initialize(versions:)
    @versions = versions
    @get_calls = []
  end

  def get(path, query: {})
    @get_calls << [path, query]
    {
      "data" => @versions.map { |version| { "attributes" => { "version" => version } } }
    }
  end
end
