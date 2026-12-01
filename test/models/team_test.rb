require "test_helper"

class TeamTest < ActiveSupport::TestCase
  setup do
    @team = teams(:one)
  end

  test "accepts a valid HTTPS client notes URL" do
    assert @team.update(
      client_notes_url: "https://example.com/notes.docx"
    )

    assert_equal "https://example.com/notes.docx",
                 @team.reload.client_notes_url
  end

  test "accepts a valid HTTP client notes URL" do
    assert @team.update(
      client_notes_url: "http://example.com/notes"
    )
  end

  test "rejects a malformed client notes URL" do
    refute @team.update(
      client_notes_url: "not-a-valid-url"
    )

    assert_includes @team.errors[:client_notes_url],
                    "must be a valid HTTP or HTTPS URL"
  end

  test "rejects unsupported client notes URL schemes" do
    invalid_urls = [
      "javascript:alert(1)",
      "ftp://example.com/notes",
      "file:///tmp/notes.docx"
    ]

    invalid_urls.each do |url|
      refute @team.update(client_notes_url: url),
             "Expected rejection of #{url}"
    end
  end

  test "rejects client notes URLs containing credentials" do
    refute @team.update(
      client_notes_url: "https://user:password@example.com/notes"
    )

    assert @team.errors[:client_notes_url].present?
  end

  test "normalizes whitespace around client notes URL" do
    @team.update!(
      client_notes_url: "  https://example.com/notes  "
    )

    assert_equal "https://example.com/notes",
                 @team.reload.client_notes_url
  end

  test "records timestamp when client notes URL is submitted" do
    assert_nil @team.client_notes_updated_at

    travel_to Time.current.change(usec: 0) do
      @team.update!(
        client_notes_url: "https://example.com/notes"
      )

      assert_equal Time.current,
                   @team.reload.client_notes_updated_at
    end
  end

  test "updates timestamp when client notes URL changes" do
    @team.update!(
      client_notes_url: "https://example.com/old-notes"
    )

    original_timestamp = @team.reload.client_notes_updated_at

    travel 1.hour do
      @team.update!(
        client_notes_url: "https://example.com/new-notes"
      )

      assert_operator @team.reload.client_notes_updated_at,
                      :>, original_timestamp
    end
  end

  test "preserves timestamp when identical URL is resubmitted" do
    @team.update!(
      client_notes_url: "https://example.com/notes"
    )

    original_timestamp = @team.reload.client_notes_updated_at

    travel 1.hour do
      @team.update!(
        client_notes_url: "https://example.com/notes"
      )

      assert_equal original_timestamp,
                   @team.reload.client_notes_updated_at
    end
  end

  test "preserves timestamp when normalized URL is unchanged" do
    @team.update!(
      client_notes_url: "https://example.com/notes"
    )

    original_timestamp = @team.reload.client_notes_updated_at

    travel 1.hour do
      @team.update!(
        client_notes_url: "  https://example.com/notes  "
      )

      assert_equal original_timestamp,
                   @team.reload.client_notes_updated_at
    end
  end

  test "preserves timestamp when unrelated attributes change" do
    @team.update!(
      client_notes_url: "https://example.com/notes"
    )

    original_timestamp = @team.reload.client_notes_updated_at

    travel 1.hour do
      @team.update!(description: "Updated description")

      assert_equal original_timestamp,
                   @team.reload.client_notes_updated_at
    end
  end

  test "preserves stored URL and timestamp after invalid update" do
    @team.update!(
      client_notes_url: "https://example.com/notes"
    )

    original_timestamp = @team.reload.client_notes_updated_at

    travel 1.hour do
      refute @team.update(client_notes_url: "invalid-url")

      @team.reload

      assert_equal "https://example.com/notes",
                   @team.client_notes_url

      assert_equal original_timestamp,
                   @team.client_notes_updated_at
    end
  end

  test "clears client notes URL and updates timestamp" do
    @team.update!(
      client_notes_url: "https://example.com/notes"
    )

    original_timestamp = @team.reload.client_notes_updated_at

    travel 1.hour do
      @team.update!(client_notes_url: "")

      @team.reload

      assert_nil @team.client_notes_url

      assert_operator @team.client_notes_updated_at,
                      :>, original_timestamp
    end
  end
end