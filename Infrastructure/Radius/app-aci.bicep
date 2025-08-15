// Import the set of Radius resources (Applications.*) into Bicep
extension radius

@description('The app ID of your Radius Application. Set automatically by the rad CLI.')
param application string

@description('The azure location.')
param azLocation string = resourceGroup().location

@description('The azure storage account name')
param storageAccountName string

@description('The cognitive service account name')
param cognitiveServiceAccountName string

@description('The azure servicebus namespace name.')
param servicebusNamespaceName string

@description('The key vault name')
param keyVaultName string

@description('The resource group for ACI deployment')
param aciResourceGroup string

@description('The managed identity resource ID for ACI')
param managedIdentityId string

var defaultSASKeyName = 'RootManageSharedAccessKey'
var sbVersion = '2022-10-01-preview'
var defaultAuthRulesResourceId = resourceId('Microsoft.ServiceBus/namespaces/authorizationRules', servicebusNamespaceName, defaultSASKeyName)

// Define the environment with ACI compute
resource env 'Applications.Core/environments@2023-10-01-preview' = {
  name: 'dapr-picture-aci-env'
  properties: {
    compute: {
      kind: 'aci'
      resourceGroup: aciResourceGroup
      identity: {
        kind: 'userAssigned'
        userAssignedIdentities: {
          '${managedIdentityId}': {}
        }
      }
    }
  }
}

resource storageAccount 'Microsoft.Storage/storageAccounts@2022-05-01' = {
  name: storageAccountName
  location: azLocation
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    supportsHttpsTrafficOnly: true
    allowBlobPublicAccess: false
  }
}

resource fileEntryContainer 'Applications.Core/extenders@2023-10-01-preview' = {
  name: 'file-entry-storage-binding'
  properties: {
    environment: env.id
    application: application
    recipe: {
      name: 'blobstoragecontainerdapr-aci'
      parameters: {
        storageAccountName: storageAccount.name
        containerName: 'file-entry'
      }
    }
  }
} 

resource notificationStorageExtender 'Applications.Core/extenders@2023-10-01-preview' = {
  name: 'notification-storage'
  properties: {
    environment: env.id
    application: application
    recipe: {
      name: 'blobstoragecontainerdapr-aci'
      parameters: {
        storageAccountName: storageAccount.name
        containerName: 'notification-storage'
      }
    }
  }
}

resource cognitiveService 'Microsoft.CognitiveServices/accounts@2022-10-01' = {
  name: cognitiveServiceAccountName
  location: azLocation
  sku: {
    name: 'F0'
  }
  kind: 'ComputerVision'
  properties: {
    customSubDomainName: cognitiveServiceAccountName
    networkAcls: {
      defaultAction: 'Allow'
    }
    publicNetworkAccess: 'Enabled'
  }
}

resource serviceBusNamespace 'Microsoft.ServiceBus/namespaces@2022-01-01-preview' = {
  name: servicebusNamespaceName
  location: azLocation
  sku: {
    name: 'Standard'
  }
}

resource keyVault 'Microsoft.KeyVault/vaults@2022-07-01' = {
  name: keyVaultName
  location: azLocation
  properties: {
    sku: {
      name: 'standard'
      family: 'A'
    }
    tenantId: subscription().tenantId
    enableSoftDelete: false
    publicNetworkAccess: 'Enabled'
    accessPolicies: []
  }
}

resource cognitiveServiceKey 'Microsoft.KeyVault/vaults/secrets@2022-07-01' = {
  parent: keyVault
  name: 'cognitive-service-key'
  properties: {
    value: cognitiveService.listKeys().key1
  }
}

// Dapr components for ACI
resource daprPubSub 'Applications.Dapr/pubSubBrokers@2023-10-01-preview' = {
  name: 'messagebus'
  properties: {
    environment: env.id
    application: application
    resourceProvisioning: 'manual'
    type: 'pubsub.azure.servicebus.queues'
    version: 'v1'
    metadata: {
      connectionString: {
        value: listkeys(defaultAuthRulesResourceId, sbVersion).primaryConnectionString
      }
    }
  }
}

resource secretStore 'Applications.Dapr/secretStores@2023-10-01-preview' = {
  name: 'secretstore'
  properties: {
    environment: env.id
    application: application
    resourceProvisioning: 'manual'
    type: 'secretstores.azure.keyvault'
    version: 'v1'
    metadata: {
      vaultName: {
        value: keyVault.name
      }
      azureTenantId: {
        value: subscription().tenantId
      }
      azureClientId: {
        value: reference(managedIdentityId, '2023-01-31').clientId
      }
    }
  }
}

resource blobStorageBinding 'Applications.Dapr/stateStores@2023-10-01-preview' = {
  name: 'blobstorage'
  properties: {
    environment: env.id
    application: application
    resourceProvisioning: 'manual'
    type: 'bindings.azure.blobstorage'
    version: 'v1'
    metadata: {
      accountName: {
        value: storageAccount.name
      }
      accountKey: {
        value: storageAccount.listKeys().keys[0].value
      }
      containerName: {
        value: 'file-entry'
      }
    }
  }
}

// Gateway for external access
resource gateway 'Applications.Core/gateways@2023-10-01-preview' = {
  name: 'dapr-picture-gateway'
  properties: {
    application: application
    hostname: {
      fullyQualifiedHostname: 'dapr-picture-analysis.${azLocation}.azurecontainer.io'
    }
    routes: [
      {
        path: '/'
        destination: 'http://gateway:80'
      }
    ]
  }
}

// Application containers
resource gatewayContainer 'Applications.Core/containers@2023-10-01-preview' = {
  name: 'gateway'
  properties: {
    application: application
    environment: env.id
    container: {
      image: 'daprpictureacr001.azurecr.io/gateway:latest'
      ports: {
        web: {
          containerPort: 80
        }
      }
    }
    extensions: [
      {
        kind: 'daprSidecar'
        appId: 'gateway'
        appPort: 80
      }
    ]
  }
}

resource computervisionContainer 'Applications.Core/containers@2023-10-01-preview' = {
  name: 'computervision'
  properties: {
    application: application
    environment: env.id
    container: {
      image: 'daprpictureacr001.azurecr.io/computervision:latest'
      env: {
        COGNITIVE_SERVICE_URL: {
          value: cognitiveService.properties.endpoint
        }
      }
      ports: {
        web: {
          containerPort: 80
        }
      }
    }
    extensions: [
      {
        kind: 'daprSidecar'
        appId: 'computervision'
        appPort: 80
      }
    ]
  }
}

resource fileServiceContainer 'Applications.Core/containers@2023-10-01-preview' = {
  name: 'file-service'
  properties: {
    application: application
    environment: env.id
    container: {
      image: 'daprpictureacr001.azurecr.io/fileservice:latest'
      ports: {
        web: {
          containerPort: 80
        }
      }
    }
    extensions: [
      {
        kind: 'daprSidecar'
        appId: 'file-service'
        appPort: 80
      }
    ]
  }
}

resource notificationContainer 'Applications.Core/containers@2023-10-01-preview' = {
  name: 'notification'
  properties: {
    application: application
    environment: env.id
    container: {
      image: 'daprpictureacr001.azurecr.io/notificationdotnet:latest'
      ports: {
        web: {
          containerPort: 80
        }
      }
    }
    extensions: [
      {
        kind: 'daprSidecar'
        appId: 'notification'
        appPort: 80
      }
    ]
  }
}

output gatewayUrl string = gateway.properties.url
output storageAccountName string = storageAccount.name
output cognitiveServiceEndpoint string = cognitiveService.properties.endpoint