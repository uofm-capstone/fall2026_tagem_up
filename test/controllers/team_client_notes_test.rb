
require "test_helper"

class TeamClientNotesTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @student_user = users(:two)
    @student = students(:one)

    @team = teams(:one)
    @other_team = teams(:two)

    @student_user.update!(
      role: :student,
      admin: false,
      is_active: true,
      temp_password_changed: true
    )

    @student.update!(user: @student_user)

    @team.update!(
      name: "Assigned Test Team",
      client_notes_url: "https://example.com/original-notes"
    )

    @other_team.update!(
      name: "Unassigned Test Team",
      semester: @team.semester,
      client_notes_url: "https://example.com/other-notes"
    )
  end

  test "administrator can update client notes" do
    sign_in @admin

    original_timestamp = @team.reload.client_notes_updated_at

    travel 1.hour do
      patch team_url(@team), params: {
        team: {
          client_notes_url: "https://example.com/admin-notes"
        }
      }

      assert_redirected_to teams_path

      @team.reload

      assert_equal "https://example.com/admin-notes",
                   @team.client_notes_url

      assert_operator @team.client_notes_updated_at,
                      :>, original_timestamp
    end
  end

  test "TA can update client notes" do
    @student_user.update!(role: :ta)
    sign_in @student_user

    original_timestamp = @other_team.reload.client_notes_updated_at

    travel 1.hour do
      patch team_url(@other_team), params: {
        team: {
          client_notes_url: "https://example.com/ta-notes"
        }
      }

      assert_redirected_to teams_path

      @other_team.reload

      assert_equal "https://example.com/ta-notes",
                   @other_team.client_notes_url

      assert_operator @other_team.client_notes_updated_at,
                      :>, original_timestamp
    end
  end

  test "student cannot update assigned team client notes" do
    sign_in @student_user

    original_attributes = @team.reload.attributes

    patch team_url(@team), params: {
      team: {
        client_notes_url: "https://example.com/unauthorized"
      }
    }

    assert_redirected_to root_path
    assert_equal original_attributes, @team.reload.attributes
  end

  test "student cannot update another team's client notes" do
    sign_in @student_user

    original_attributes = @other_team.reload.attributes

    patch team_url(@other_team), params: {
      team: {
        client_notes_url: "https://example.com/unauthorized"
      }
    }

    assert_redirected_to root_path
    assert_equal original_attributes, @other_team.reload.attributes
  end

  test "guest cannot update client notes" do
    @student_user.update!(role: :guest)
    sign_in @student_user

    original_attributes = @team.reload.attributes

    patch team_url(@team), params: {
      team: {
        client_notes_url: "https://example.com/guest-notes"
      }
    }

    assert_redirected_to root_path
    assert_equal original_attributes, @team.reload.attributes
  end

  test "unauthenticated user cannot update client notes" do
    original_attributes = @team.reload.attributes

    patch team_url(@team), params: {
      team: {
        client_notes_url: "https://example.com/unauthorized"
      }
    }

    assert_redirected_to new_user_session_path
    assert_equal original_attributes, @team.reload.attributes
  end

  test "invalid client notes submission preserves existing data" do
    sign_in @admin

    post select_semester_url(@team.semester)

    original_attributes = @team.reload.attributes

    patch team_url(@team), params: {
      team: {
        client_notes_url: "invalid-url"
      }
    }

    assert_response :unprocessable_entity
    assert_equal original_attributes, @team.reload.attributes
  end

  test "administrator can remove client notes" do
    sign_in @admin

    original_timestamp = @team.reload.client_notes_updated_at

    travel 1.hour do
      patch team_url(@team), params: {
        team: {
          client_notes_url: ""
        }
      }

      assert_redirected_to teams_path

      @team.reload

      assert_nil @team.client_notes_url

      assert_operator @team.client_notes_updated_at,
                      :>, original_timestamp
    end
  end

  test "resubmitting identical URL preserves timestamp" do
    sign_in @admin

    original_timestamp = @team.reload.client_notes_updated_at
    original_url = @team.client_notes_url

    travel 1.hour do
      patch team_url(@team), params: {
        team: {
          client_notes_url: original_url
        }
      }

      assert_redirected_to teams_path

      @team.reload

      assert_equal original_url, @team.client_notes_url
      assert_equal original_timestamp, @team.client_notes_updated_at
    end
  end

  test "administrator cannot directly override notes timestamp" do
    sign_in @admin

    original_timestamp = @team.reload.client_notes_updated_at

    patch team_url(@team), params: {
      team: {
        client_notes_url: @team.client_notes_url,
        client_notes_updated_at: "2000-01-01 00:00:00"
      }
    }

    assert_redirected_to teams_path
    assert_equal original_timestamp,
                 @team.reload.client_notes_updated_at
  end

  test "student can view assigned team notes without editing controls" do
    sign_in @student_user

    get teams_url

    assert_response :success

    assert_select "a.link-button.available", text: "Client Notes" do |links|
      assert_equal 1, links.size
      assert_equal @team.client_notes_url, links.first["href"]
    end

    assert_select "div#editTeamModal-#{@team.id}", count: 0
    assert_select "div#clientNotesModal-#{@team.id}", count: 0

    assert_no_match "Unassigned Test Team", response.body
  end

  test "missing client notes indicator is not clickable" do
    @team.update!(client_notes_url: nil)

    sign_in @student_user

    get teams_url

    assert_response :success

    assert_select "span.link-button.missing",
                  text: "Client Notes",
                  count: 1

    assert_select "a.link-button",
                  text: "Client Notes",
                  count: 0
  end
end
