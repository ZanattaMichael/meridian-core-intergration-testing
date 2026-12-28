// The stop switch: a consumption Logic App the budget calls through an action
// group. It (1) assigns the deny-all policy to the test group, so nothing new can
// be made there, then (2) deploys an empty template to the test group in Complete
// mode, which deletes every resource in that group and nothing outside it.
// Its identity is granted Contributor and Resource Policy Contributor on the test
// group only (test-group.bicep).
param location string
param testGroupId string
param denyAllDefinitionId string
param email string

// Ends in a slash; group ids start with one.
var arm = environment().resourceManager
var groupUrl = '${arm}${substring(testGroupId, 1)}'
var auth = {
  type: 'ManagedServiceIdentity'
  audience: arm
}

resource workflow 'Microsoft.Logic/workflows@2019-05-01' = {
  name: 'meridian-e2e-stop-switch'
  location: location
  tags: {
    purpose: 'meridian-e2e-guard'
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    state: 'Enabled'
    definition: {
      '$schema': 'https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#'
      contentVersion: '1.0.0.0'
      triggers: {
        manual: {
          type: 'Request'
          kind: 'Http'
          inputs: {
            schema: {}
          }
        }
      }
      actions: {
        Deny_new_resources: {
          type: 'Http'
          runAfter: {}
          inputs: {
            method: 'PUT'
            uri: '${groupUrl}/providers/Microsoft.Authorization/policyAssignments/meridian-e2e-budget-stop?api-version=2022-06-01'
            body: {
              properties: {
                displayName: 'Meridian e2e: budget spent, nothing new'
                description: 'Set by the stop switch when the monthly budget was spent. Delete this assignment to resume: cloud/azure/guardrails.sh --resume.'
                policyDefinitionId: denyAllDefinitionId
                enforcementMode: 'Default'
              }
            }
            authentication: auth
          }
        }
        Delete_everything_in_the_test_group: {
          type: 'Http'
          runAfter: {
            Deny_new_resources: [
              'Succeeded'
              'Failed'
            ]
          }
          inputs: {
            method: 'PUT'
            uri: '${groupUrl}/providers/Microsoft.Resources/deployments/meridian-e2e-budget-stop?api-version=2021-04-01'
            body: {
              properties: {
                mode: 'Complete'
                template: {
                  '$schema': 'https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#'
                  contentVersion: '1.0.0.0'
                  resources: []
                }
              }
            }
            authentication: auth
          }
        }
      }
      outputs: {}
    }
  }
}

resource trigger 'Microsoft.Logic/workflows/triggers@2019-05-01' existing = {
  parent: workflow
  name: 'manual'
}

resource actionGroup 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: 'meridian-e2e-stop'
  location: 'Global'
  tags: {
    purpose: 'meridian-e2e-guard'
  }
  properties: {
    groupShortName: 'mer-e2e-stop'
    enabled: true
    emailReceivers: [
      {
        name: 'owner'
        emailAddress: email
        useCommonAlertSchema: true
      }
    ]
    logicAppReceivers: [
      {
        name: 'stop-switch'
        resourceId: workflow.id
        callbackUrl: trigger.listCallbackUrl().value
        useCommonAlertSchema: true
      }
    ]
  }
}

output principalId string = workflow.identity.principalId
output workflowId string = workflow.id
output actionGroupId string = actionGroup.id
