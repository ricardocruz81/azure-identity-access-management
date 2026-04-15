// main.bicep
// Identity & Access Management Solution
// Zero-trust: Managed Identities + RBAC + Key Vault, no passwords in code

@description('Azure region')
param location string = resourceGroup().location

@description('Environment')
@allowed(['dev', 'test', 'prod'])
param environment string = 'dev'

param appName string = 'myapp'

var prefix = '${appName}-${environment}'
var uniqueSuffix = uniqueString(resourceGroup().id)

// ── User Managed Identity (shared across multiple resources) ──────────────────
resource managedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${prefix}'
  location: location
}

// ── Key Vault ─────────────────────────────────────────────────────────────────
resource keyVault 'Microsoft.KeyVault/vaults@2023-02-01' = {
  name: 'kv-${prefix}-${uniqueSuffix}'
  location: location
  properties: {
    sku: { family: 'A', name: 'standard' }
    tenantId: subscription().tenantId
    enableRbacAuthorization: true           // RBAC mode — not legacy access policies
    enableSoftDelete: true
    softDeleteRetentionInDays: environment == 'prod' ? 90 : 7
    enablePurgeProtection: environment == 'prod' ? true : false
    networkAcls: {
      bypass: 'AzureServices'
      defaultAction: environment == 'prod' ? 'Deny' : 'Allow'
    }
  }
}

// ── Grant Managed Identity: Key Vault Secrets User ───────────────────────────
var kvSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'

resource kvRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(keyVault.id, managedIdentity.id, kvSecretsUserRoleId)
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', kvSecretsUserRoleId)
    principalId: managedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// ── Storage Account (managed identity access — no SAS tokens) ─────────────────
resource storageAccount 'Microsoft.Storage/storageAccounts@2023-01-01' = {
  name: 'st${replace(prefix, '-', '')}${uniqueSuffix}'
  location: location
  sku: { name: 'Standard_LRS' }
  kind: 'StorageV2'
  properties: {
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
  }
}

// Grant Managed Identity: Storage Blob Data Reader
var blobDataReaderRoleId = '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1'

resource storageRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(storageAccount.id, managedIdentity.id, blobDataReaderRoleId)
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', blobDataReaderRoleId)
    principalId: managedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// ── App Service (uses Managed Identity — no passwords) ────────────────────────
resource hostingPlan 'Microsoft.Web/serverfarms@2022-09-01' = {
  name: 'asp-${prefix}'
  location: location
  sku: { name: environment == 'prod' ? 'P1v3' : 'B1' }
}

resource appService 'Microsoft.Web/sites@2022-09-01' = {
  name: 'app-${prefix}-${uniqueSuffix}'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: { '${managedIdentity.id}': {} }
  }
  properties: {
    serverFarmId: hostingPlan.id
    httpsOnly: true
    siteConfig: {
      minTlsVersion: '1.2'
      appSettings: [
        { name: 'AZURE_CLIENT_ID',          value: managedIdentity.properties.clientId }
        { name: 'KEY_VAULT_URL',            value: keyVault.properties.vaultUri }
        { name: 'STORAGE_ACCOUNT_URL',      value: storageAccount.properties.primaryEndpoints.blob }
        { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', value: '' } // Set post-deploy
      ]
    }
  }
}

// ── Diagnostic Settings (all resource logs → Log Analytics) ──────────────────
resource kvDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-${keyVault.name}'
  scope: keyVault
  properties: {
    logs: [
      { category: 'AuditEvent'; enabled: true }
    ]
    metrics: [
      { category: 'AllMetrics'; enabled: true }
    ]
  }
}

// ── Outputs ───────────────────────────────────────────────────────────────────
output managedIdentityClientId string   = managedIdentity.properties.clientId
output managedIdentityPrincipalId string = managedIdentity.properties.principalId
output keyVaultUri string               = keyVault.properties.vaultUri
output storageAccountName string        = storageAccount.name
output appServiceName string            = appService.name
