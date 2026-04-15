# Identity & Access Management Solution

## Overview
A Zero Trust identity and access management reference architecture using Azure Active Directory (Entra ID), Managed Identities, Role-Based Access Control (RBAC), and Azure Key Vault. Services authenticate using Managed Identities — no passwords or connection strings in code.

## Zero Trust Principles Applied
- **Verify explicitly**: Every request validated via AAD token
- **Least privilege**: Fine-grained RBAC roles, no Owner unless required
- **Assume breach**: Network controls + logging on all resource access

## Architecture
```
[Application Code]
  │ No passwords in code
  │ Uses: DefaultAzureCredential
  ▼
[Managed Identity]  ──▶  Authenticates to Azure AD
                                │
                    ┌───────────┼──────────────┐
                    ▼           ▼              ▼
              [Key Vault]  [Storage]   [Azure SQL]
               (secrets)   (blobs)    (AAD auth)
               RBAC role   RBAC role  db_owner role
```

## IAM Components
| Component | Purpose |
|-----------|---------|
| System Managed Identity | Per-resource identity, AAD managed |
| User Managed Identity | Shared identity across multiple resources |
| Azure AD App Registration | External app authentication |
| Azure AD Groups | Role assignment via group membership |
| RBAC Role Assignments | Fine-grained resource permissions |
| Key Vault Access Policies | Secret/key/cert access control |
| Conditional Access | MFA, compliant device enforcement |

## RBAC Role Strategy
```
Subscription Level:
  └── Reader (monitoring team)

Resource Group Level:
  ├── Contributor (DevOps pipeline service principal)
  └── Reader (dev team)

Resource Level:
  ├── Key Vault Secrets User (app managed identity)
  ├── Storage Blob Data Reader (function managed identity)
  └── SQL DB Contributor (migration service principal)
```

## Managed Identity Setup (Bicep)
```bicep
resource appService 'Microsoft.Web/sites@2022-09-01' = {
  name: 'app-myapp-prod'
  identity: { type: 'SystemAssigned' }
  // ...
}

// Grant Key Vault access
resource kvRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4633458b-17de-408a-b874-0445c86b69e6') // Key Vault Secrets User
    principalId: appService.identity.principalId
    principalType: 'ServicePrincipal'
  }
}
```

## Code: No Passwords
```csharp
// DefaultAzureCredential tries: Managed Identity → VS credentials → CLI credentials
var credential = new DefaultAzureCredential();

// Key Vault — no connection string
var kvClient = new SecretClient(new Uri("https://kv-myapp.vault.azure.net"), credential);

// Storage — no SAS token
var blobClient = new BlobServiceClient(new Uri("https://stmyapp.blob.core.windows.net"), credential);

// SQL — no password
var conn = new SqlConnection("Server=sql-myapp.database.windows.net;Authentication=Active Directory Managed Identity;");
```

## Folder Structure
```
10-identity-access-management/
├── bicep/
│   ├── main.bicep
│   └── modules/
│       ├── managed-identity.bicep
│       ├── role-assignments.bicep
│       └── keyvault.bicep
├── src/
│   └── SampleApp/                  # Demo app using DefaultAzureCredential
├── scripts/
│   ├── Audit-RoleAssignments.ps1   # Report all RBAC assignments
│   └── Rotate-ServicePrincipal.ps1 # Rotate SP credentials
└── docs/
    ├── rbac-matrix.md              # Who has what access
    ├── zero-trust-checklist.md
    └── conditional-access-policy.md
```

## License
MIT
