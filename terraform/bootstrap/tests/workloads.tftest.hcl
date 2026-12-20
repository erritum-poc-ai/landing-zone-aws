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

run "empty_workloads_creates_zero_workload_resources" {
  command = plan

  assert {
    condition     = length(tfe_project.workloads) == 0 && length(tfe_workspace.workloads) == 0
    error_message = "Phase 0 default must not create workload project or workspaces until opted in."
  }
}

run "workload_workspaces_wire_oidc_isolation_and_backup_access" {
  command = plan

  override_resource {
    target = tfe_workspace.workloads["abs-explorer-prod"]
    values = { id = "ws-3333333333333331" }
  }

  override_resource {
    target = tfe_workspace.workloads["abs-explorer-dev"]
    values = { id = "ws-3333333333333332" }
  }

  variables {
    workload_workspaces = {
      "abs-explorer-prod" = {
        repo           = "abs-explorer"
        environment    = "prod"
        apply_role_arn = "arn:aws:iam::222222222222:role/erritum/hcp-workspaces/erritum-abs-explorer-prod-hcp-deploy-apply"
        plan_role_arn  = "arn:aws:iam::222222222222:role/erritum/hcp-workspaces/erritum-abs-explorer-prod-hcp-deploy-plan"
        auto_apply     = false
      }
      "abs-explorer-dev" = {
        repo           = "abs-explorer"
        environment    = "dev"
        apply_role_arn = "arn:aws:iam::333333333333:role/erritum/hcp-workspaces/erritum-abs-explorer-dev-hcp-deploy"
        auto_apply     = false
      }
    }
  }

  assert {
    condition     = length(tfe_project.workloads) == 1 && tfe_project.workloads[0].name == "erritum-workloads"
    error_message = "Workload workspaces must be grouped under the dedicated erritum-workloads HCP project."
  }

  assert {
    condition     = tfe_workspace.workloads["abs-explorer-prod"].auto_apply == false && tfe_workspace_settings.workloads["abs-explorer-prod"].global_remote_state == false && tfe_workspace_settings.workloads["abs-explorer-dev"].global_remote_state == false
    error_message = "Workload workspaces must keep global_remote_state off and prod auto_apply off."
  }

  assert {
    condition     = tfe_variable.workload_aws_plan_role["abs-explorer-prod"].key == "TFC_AWS_PLAN_ROLE_ARN" && tfe_variable.workload_aws_apply_role["abs-explorer-prod"].key == "TFC_AWS_APPLY_ROLE_ARN" && tfe_variable.workload_aws_run_role["abs-explorer-dev"].key == "TFC_AWS_RUN_ROLE_ARN"
    error_message = "Split plan/apply variables must be configured for prod and single run role for non-split dev."
  }

  assert {
    condition     = tfe_variable.workload_aws_region["abs-explorer-dev"].value == "ap-southeast-2"
    error_message = "The existing Sydney workspace must inherit the reviewed Region."
  }

  assert {
    condition     = length(tfe_team_access.state_backup_reader) == 10 && contains(keys(tfe_team_access.state_backup_reader), "abs-explorer-prod") && contains(keys(tfe_team_access.state_backup_reader), "abs-explorer-dev")
    error_message = "Onboarded workload workspaces must automatically receive read-only state-backup-readers grants."
  }
}

run "workload_other_region_is_rejected" {
  command = plan
  variables {
    workload_workspaces = {
      "sample-dev" = {
        repo           = "sample"
        environment    = "dev"
        apply_role_arn = "arn:aws:iam::333333333333:role/example"
        primary_region = "ap-southeast-4"
      }
    }
  }
  expect_failures = [var.workload_workspaces]
}

run "workload_vcs_requires_installation" {
  command = plan

  variables {
    workload_workspaces = {
      "abs-explorer-dev" = {
        repo           = "abs-explorer"
        environment    = "dev"
        apply_role_arn = "arn:aws:iam::333333333333:role/erritum/hcp-workspaces/erritum-abs-explorer-dev-hcp-deploy"
        vcs_enabled    = true
      }
    }
  }

  expect_failures = [tfe_workspace.workloads]
}

run "workload_ci_team_provisions_scoped_apply_team_without_org_access" {
  command = plan

  override_resource {
    target = tfe_workspace.workloads["stock-compare-dev"]
    values = { id = "ws-5555555555555551" }
  }

  variables {
    workload_workspaces = {
      "stock-compare-dev" = {
        repo           = "stock-compare"
        environment    = "dev"
        apply_role_arn = "arn:aws:iam::333333333333:role/erritum/hcp-workspaces/erritum-stock-compare-dev-hcp-deploy-apply"
        plan_role_arn  = "arn:aws:iam::333333333333:role/erritum/hcp-workspaces/erritum-stock-compare-dev-hcp-deploy-plan"
        vcs_enabled    = false
        create_ci_team = true
      }
    }
  }

  assert {
    condition     = length(tfe_team.workload_ci) == 1 && tfe_team.workload_ci["stock-compare-dev"].name == "team-stock-compare-dev-ci" && tfe_team.workload_ci["stock-compare-dev"].visibility == "secret" && tfe_team.workload_ci["stock-compare-dev"].allow_member_token_management == false
    error_message = "create_ci_team = true must provision a secret per-workspace HCP CI team with member token management disabled."
  }

  assert {
    condition     = tfe_team_access.workload_ci["stock-compare-dev"].permissions[0].runs == "apply" && tfe_team_access.workload_ci["stock-compare-dev"].permissions[0].variables == "none" && tfe_team_access.workload_ci["stock-compare-dev"].permissions[0].state_versions == "read-outputs"
    error_message = "Workload CI team access must grant only runs=apply and state_versions=read-outputs with no variable write access."
  }
}

run "workload_ci_team_rejects_simultaneous_vcs_trigger" {
  command = plan

  variables {
    workload_workspaces = {
      "stock-compare-dev" = {
        repo           = "stock-compare"
        environment    = "dev"
        apply_role_arn = "arn:aws:iam::333333333333:role/example"
        vcs_enabled    = true
        create_ci_team = true
      }
    }
  }

  expect_failures = [var.workload_workspaces]
}
