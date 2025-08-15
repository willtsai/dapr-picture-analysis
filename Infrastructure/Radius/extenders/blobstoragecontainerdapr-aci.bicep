@description('Radius-provided object containing information about the resource calling the Recipe')
param context object

@description('The storage account which already exists.')
param storageAccountName string

@description('The container name which is used in the dapr binding.')
param containerName string

resource storageAccount 'Microsoft.Storage/storageAccounts@2022-05-01' existing = {
  name: storageAccountName
}

resource storageContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2022-05-01' = {
  name: '${storageAccount.name}/default/${containerName}'
  properties: {
    publicAccess: 'None'
  }
} 

// For ACI environments, we create the Dapr component as a Radius resource
// instead of directly as a Kubernetes resource
var daprType = 'bindings.azure.blobstorage'
var daprVersion = 'v1'

output result object = {
  values: {
    type: daprType
    version: daprVersion  
    metadata: [
      {
        name: 'accountName'
        value: storageAccount.name
      }
      {
        name: 'accountKey'
        value: storageAccount.listKeys().keys[0].value
      }
      {
        name: 'containerName'
        value: containerName
      }
    ]
  }
}