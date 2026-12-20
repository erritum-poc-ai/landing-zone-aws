mock_provider "aws" {
  override_during = plan
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
}

mock_provider "tfe" {
  override_during = plan
  mock_data "tfe_workspace" {
    defaults = { id = "ws-1111111111111111" }
  }
  mock_resource "tfe_workspace" {
    defaults = { id = "ws-2222222222222222" }
  }
  mock_resource "tfe_team" {
    defaults = { id = "team-3333333333333333" }
  }
  mock_resource "tfe_project" {
    defaults = { id = "prj-4444444444444444" }
  }
}

override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-bootstrap"]
  values = { id = "ws-1111111111111111" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-org"]
  values = { id = "ws-1111111111111112" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-identity"]
  values = { id = "ws-1111111111111113" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-security"]
  values = { id = "ws-1111111111111114" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-posture"]
  values = { id = "ws-1111111111111115" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-posture-management-reader"]
  values = { id = "ws-1111111111111116" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-posture-archive-reader"]
  values = { id = "ws-1111111111111117" }
}

variables {
  aws_management_account_id = "111111111111"
  manage_hcp_workspaces     = true
}

run "empty_workload_baselines_creates_zero_resources" {
  command = plan

  assert {
    condition     = length(tfe_workspace.workload_baselines) == 0 && length(module.workload_baseline_role) == 0
    error_message = "Default empty workload_baseline_workspaces must not create any baseline workspace or role."
  }
}

run "workload_baseline_wires_scoped_assume_role_workspace_and_backup_access" {
  command = plan

  override_resource {
    override_during = plan
    target          = tfe_workspace.workload_baselines["stock-compare-dev"]
    values          = { id = "ws-5555555555555551" }
  }

  variables {
    workload_baseline_workspaces = {
      "stock-compare-dev" = {
        repo                = "stock-compare"
        environment         = "dev"
        cost_centre         = "cc-stock-compare"
        data_classification = "public"
      }
    }
    workload_baseline_account_ids = {
      "stock-compare-dev" = "333333333333"
    }
  }

  assert {
    condition     = tfe_workspace.workload_baselines["stock-compare-dev"].name == "erritum-lz-baseline-stock-compare-dev" && tfe_workspace.workload_baselines["stock-compare-dev"].working_directory == "terraform/workload-baseline" && tfe_workspace.workload_baselines["stock-compare-dev"].auto_apply == false
    error_message = "Baseline workspace must use expected name, working_directory, and manual apply."
  }

  assert {
    condition     = tfe_workspace_settings.workload_baselines["stock-compare-dev"].global_remote_state == false && tfe_variable.workload_baseline_expected_account_id["stock-compare-dev"].sensitive == true
    error_message = "Baseline workspace must disable global remote state and mark expected_account_id sensitive."
  }

  assert {
    condition     = toset(data.aws_iam_policy_document.workload_baseline_assume["stock-compare-dev"].statement[0].actions) == toset(["sts:AssumeRole"]) && contains(data.aws_iam_policy_document.workload_baseline_assume["stock-compare-dev"].statement[0].resources, "arn:aws:iam::333333333333:role/OrganizationAccountAccessRole")
    error_message = "Management Account baseline OIDC role must only allow sts:AssumeRole into the exact target workload account role."
  }

  assert {
    condition     = contains(keys(tfe_team_access.state_backup_reader), "erritum-lz-baseline-stock-compare-dev")
    error_message = "Workload baseline workspace must automatically receive read-only state-backup-readers access."
  }
}

run "workload_baseline_requires_matching_sensitive_account_id" {
  command = plan

  variables {
    workload_baseline_workspaces = {
      "stock-compare-dev" = {
        repo                = "stock-compare"
        environment         = "dev"
        cost_centre         = "cc-stock-compare"
        data_classification = "public"
      }
    }
    workload_baseline_account_ids = {}
  }

  expect_failures = [tfe_workspace.workload_baselines]
}
