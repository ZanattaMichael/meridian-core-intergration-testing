// Spending guardrails for the suite's Azure resource group. Deployed once by
// cloud/azure/guardrails.sh as a subscription Owner (docs/cloud-setup.md#spending-guardrails).
//
// - Policy on the test group: only the resource types and cheap SKUs the suite uses.
// - A monthly budget on the test group: email at 50% actual and 100% forecast.
// - A stop switch: at 100% actual, a Logic App in a separate group denies every new
//   resource in the test group and deletes everything in it. Its identity can write
//   to the test group only.
targetScope = 'subscription'

@description('The suite\'s resource group (made by cloud/azure/bootstrap.sh).')
param groupName string = 'meridian-e2e'

@description('Group that holds the stop switch. Not the test group: the switch must survive the wipe.')
param guardGroupName string = 'meridian-e2e-guard'

@description('Region of the stop switch. Needs Logic Apps.')
param guardLocation string = 'eastus'

@description('Monthly budget in the billing currency.')
@minValue(1)
param budgetAmount int = 5

@description('Who gets the budget emails.')
param budgetEmail string

@description('First day of the budget, YYYY-MM-01. The script keeps an existing budget\'s start.')
param budgetStartDate string

@description('VM sizes the suite may create.')
param allowedVmSizes array = [
  'Standard_B1s'
]

@description('Storage account SKUs.')
param allowedStorageSkus array = [
  'Standard_LRS'
]

@description('App Service plan SKUs. Y1 is the Functions consumption plan.')
param allowedPlanSkus array = [
  'Y1'
]

@description('Service Bus tiers.')
param allowedServiceBusTiers array = [
  'Basic'
]

@description('Resource types the suite creates (ones with a location and tags; child resources follow their parent).')
param allowedResourceTypes array = [
  // free and compute tiers
  'Microsoft.Network/virtualNetworks'
  'Microsoft.Network/networkSecurityGroups'
  'Microsoft.Network/networkInterfaces'
  'Microsoft.Network/publicIPAddresses'
  'Microsoft.Network/networkWatchers'
  'Microsoft.Storage/storageAccounts'
  'Microsoft.Compute/virtualMachines'
  'Microsoft.Compute/virtualMachines/extensions'
  'Microsoft.Compute/disks'
  // services tier
  'Microsoft.ManagedIdentity/userAssignedIdentities'
  'Microsoft.OperationalInsights/workspaces'
  'Microsoft.Insights/components'
  'Microsoft.Insights/actionGroups'
  'Microsoft.AlertsManagement/smartDetectorAlertRules'
  'Microsoft.KeyVault/vaults'
  'Microsoft.Web/serverFarms'
  'Microsoft.Web/sites'
  'Microsoft.Logic/workflows'
  'Microsoft.EventGrid/topics'
  'Microsoft.ServiceBus/namespaces'
  'Microsoft.App/managedEnvironments'
  'Microsoft.App/containerApps'
]

// Built-in policy "Allowed resource types" (github.com/Azure/azure-policy, General/AllowedResourceTypes_Deny.json).
var allowedTypesBuiltIn = tenantResourceId('Microsoft.Authorization/policyDefinitions', 'a08ec900-254a-4555-9bf5-e42af04b5c5c')

resource testGroup 'Microsoft.Resources/resourceGroups@2024-03-01' existing = {
  name: groupName
}

resource guardGroup 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: guardGroupName
  location: guardLocation
  tags: {
    purpose: 'meridian-e2e-guard'
  }
}

resource cheapSkus 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: 'meridian-e2e-cheap-skus'
  properties: {
    policyType: 'Custom'
    mode: 'Indexed'
    displayName: 'Meridian e2e: cheap SKUs only'
    description: 'Denies VM sizes, storage SKUs, App Service plan SKUs and Service Bus tiers outside the lists.'
    parameters: {
      vmSizes: { type: 'Array' }
      storageSkus: { type: 'Array' }
      planSkus: { type: 'Array' }
      serviceBusTiers: { type: 'Array' }
    }
    policyRule: {
      if: {
        anyOf: [
          {
            allOf: [
              { field: 'type', equals: 'Microsoft.Compute/virtualMachines' }
              { not: { field: 'Microsoft.Compute/virtualMachines/sku.name', in: '[parameters(\'vmSizes\')]' } }
            ]
          }
          {
            allOf: [
              { field: 'type', equals: 'Microsoft.Storage/storageAccounts' }
              { not: { field: 'Microsoft.Storage/storageAccounts/sku.name', in: '[parameters(\'storageSkus\')]' } }
            ]
          }
          {
            allOf: [
              { field: 'type', equals: 'Microsoft.Web/serverFarms' }
              { not: { field: 'Microsoft.Web/serverFarms/sku.name', in: '[parameters(\'planSkus\')]' } }
            ]
          }
          {
            allOf: [
              { field: 'type', equals: 'Microsoft.ServiceBus/namespaces' }
              { not: { field: 'Microsoft.ServiceBus/namespaces/sku.tier', in: '[parameters(\'serviceBusTiers\')]' } }
            ]
          }
        ]
      }
      then: {
        effect: 'deny'
      }
    }
  }
}

// Assigned by the stop switch only. Mode All: every new resource, child or not.
// Deletes are never denied, so destroys and sweeps still work.
resource denyAll 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: 'meridian-e2e-budget-stop'
  properties: {
    policyType: 'Custom'
    mode: 'All'
    displayName: 'Meridian e2e: budget spent, nothing new'
    description: 'Assigned to the test group by the stop switch when the budget is spent. Delete the assignment to resume.'
    policyRule: {
      if: {
        field: 'type'
        notEquals: 'Microsoft.Resources/deployments'
      }
      then: {
        effect: 'deny'
      }
    }
  }
}

// The stop switch assigns denyAll at the group; Azure checks that the caller can
// read the definition, which lives at the subscription. Read only, nothing else.
resource policyReader 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, 'meridian-e2e-policy-reader')
  properties: {
    roleName: 'Meridian e2e policy reader'
    description: 'Read policy definitions. Used by the meridian-e2e stop switch.'
    type: 'CustomRole'
    permissions: [
      {
        actions: [
          'Microsoft.Authorization/policyDefinitions/read'
        ]
        notActions: []
      }
    ]
    assignableScopes: [
      subscription().id
    ]
  }
}

module stopSwitch 'stop-switch.bicep' = {
  name: 'meridian-e2e-stop-switch'
  scope: guardGroup
  params: {
    location: guardLocation
    testGroupId: testGroup.id
    denyAllDefinitionId: denyAll.id
    email: budgetEmail
  }
}

resource readerAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, policyReader.id, 'meridian-e2e-stop-switch')
  properties: {
    roleDefinitionId: policyReader.id
    principalId: stopSwitch.outputs.principalId
    principalType: 'ServicePrincipal'
  }
}

module testGroupRules 'test-group.bicep' = {
  name: 'meridian-e2e-guardrails'
  scope: testGroup
  params: {
    allowedTypesDefinitionId: allowedTypesBuiltIn
    allowedResourceTypes: allowedResourceTypes
    cheapSkusDefinitionId: cheapSkus.id
    allowedVmSizes: allowedVmSizes
    allowedStorageSkus: allowedStorageSkus
    allowedPlanSkus: allowedPlanSkus
    allowedServiceBusTiers: allowedServiceBusTiers
    stopPrincipalId: stopSwitch.outputs.principalId
    actionGroupId: stopSwitch.outputs.actionGroupId
    budgetAmount: budgetAmount
    budgetEmail: budgetEmail
    budgetStartDate: budgetStartDate
  }
}

output stopSwitchWorkflowId string = stopSwitch.outputs.workflowId
