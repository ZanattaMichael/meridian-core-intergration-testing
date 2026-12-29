// What lands on the test group itself: the two policy assignments, the stop
// switch's roles (this group only) and the budget.
param allowedTypesDefinitionId string
param allowedResourceTypes array
param cheapSkusDefinitionId string
param allowedVmSizes array
param allowedStorageSkus array
param allowedPlanSkus array
param allowedServiceBusTiers array
param stopPrincipalId string
param actionGroupId string
param budgetAmount int
param budgetEmail string
param budgetStartDate string

// Built-in role ids: https://learn.microsoft.com/azure/role-based-access-control/built-in-roles
var contributor = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'b24988ac-6180-42a0-ab88-20f7382dd24c')
var resourcePolicyContributor = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '36243c78-bf99-498c-9df9-86d9f8d28608')

resource allowedTypes 'Microsoft.Authorization/policyAssignments@2022-06-01' = {
  name: 'meridian-e2e-allowed-types'
  properties: {
    displayName: 'Meridian e2e: allowed resource types'
    description: 'Only the resource types the suite creates. List: cloud/azure/guardrails/main.bicep.'
    policyDefinitionId: allowedTypesDefinitionId
    parameters: {
      listOfResourceTypesAllowed: { value: allowedResourceTypes }
    }
  }
}

resource cheapSkus 'Microsoft.Authorization/policyAssignments@2022-06-01' = {
  name: 'meridian-e2e-cheap-skus'
  properties: {
    displayName: 'Meridian e2e: cheap SKUs only'
    description: 'Lists: cloud/azure/guardrails/main.bicep.'
    policyDefinitionId: cheapSkusDefinitionId
    parameters: {
      vmSizes: { value: allowedVmSizes }
      storageSkus: { value: allowedStorageSkus }
      planSkus: { value: allowedPlanSkus }
      serviceBusTiers: { value: allowedServiceBusTiers }
    }
  }
}

resource stopContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, stopPrincipalId, contributor)
  properties: {
    roleDefinitionId: contributor
    principalId: stopPrincipalId
    principalType: 'ServicePrincipal'
  }
}

resource stopPolicy 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, stopPrincipalId, resourcePolicyContributor)
  properties: {
    roleDefinitionId: resourcePolicyContributor
    principalId: stopPrincipalId
    principalType: 'ServicePrincipal'
  }
}

// Cost figures reach Azure hours late, so 100% actual can fire after the spend
// has gone past it. The forecast email comes first.
resource budget 'Microsoft.Consumption/budgets@2021-10-01' = {
  name: 'meridian-e2e-guard'
  properties: {
    category: 'Cost'
    amount: budgetAmount
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: budgetStartDate
    }
    notifications: {
      actual50: {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: 50
        thresholdType: 'Actual'
        contactEmails: [budgetEmail]
      }
      forecast100: {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: 100
        thresholdType: 'Forecasted'
        contactEmails: [budgetEmail]
      }
      actual100Stop: {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: 100
        thresholdType: 'Actual'
        contactEmails: [budgetEmail]
        contactGroups: [actionGroupId]
      }
    }
  }
}
