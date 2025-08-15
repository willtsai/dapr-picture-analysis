# Radius Azure Container Instances Deployment

This guide shows how to deploy the Dapr Picture Analysis application to Azure Container Instances using Radius.

## Prerequisites

Ensure that the following applications are present:

- [Docker](https://docs.docker.com/desktop/)
- [Radius](https://docs.radapp.io/installation/)
- [Azure CLI](https://docs.microsoft.com/en-us/cli/azure/install-azure-cli)

## Setup Azure Resources

### 1. Create Resource Groups

Create resource groups for your application and ACI deployment:

```bash
# Resource group for Azure services (storage, cognitive services, etc.)
az group create --name dapr-picture-rg --location eastus

# Resource group for ACI deployment
az group create --name dapr-picture-aci-rg --location eastus
```

### 2. Create Managed Identity

Create a user-assigned managed identity for ACI:

```bash
az identity create \
  --name dapr-picture-identity \
  --resource-group dapr-picture-rg
```

Get the identity details:

```bash
# Get the managed identity resource ID
IDENTITY_ID=$(az identity show --name dapr-picture-identity --resource-group dapr-picture-rg --query id --output tsv)

# Get the client ID
CLIENT_ID=$(az identity show --name dapr-picture-identity --resource-group dapr-picture-rg --query clientId --output tsv)

# Get the principal ID for role assignments
PRINCIPAL_ID=$(az identity show --name dapr-picture-identity --resource-group dapr-picture-rg --query principalId --output tsv)
```

### 3. Assign Required Permissions

Assign necessary roles to the managed identity:

```bash
# Get subscription ID
SUBSCRIPTION_ID=$(az account show --query id --output tsv)

# Contributor role for the main resource group
az role assignment create \
  --assignee $PRINCIPAL_ID \
  --role "Contributor" \
  --scope "/subscriptions/$SUBSCRIPTION_ID/resourceGroups/dapr-picture-rg"

# ACI Contributor role for the ACI resource group
az role assignment create \
  --assignee $PRINCIPAL_ID \
  --role "Azure Container Instance Contributor" \
  --scope "/subscriptions/$SUBSCRIPTION_ID/resourceGroups/dapr-picture-aci-rg"

# Key Vault access (will be configured in the bicep template)
```

### 4. Configure Container Registry Access

Enable anonymous pull for your container registry (or configure authentication):

```bash
az acr update --name daprpictureacr001 --anonymous-pull-enabled
```

## Initialize Radius Environment

### 1. Initialize Radius

```bash
rad init
```

### 2. Configure Azure Provider

Register Azure credentials with Radius:

```bash
rad credential register azure \
  --client-id $CLIENT_ID \
  --client-secret <client-secret-if-using-service-principal> \
  --tenant-id $(az account show --query tenantId --output tsv)
```

Or use managed identity (recommended):

```bash
rad credential register azure sp \
  --client-id $CLIENT_ID \
  --tenant-id $(az account show --query tenantId --output tsv)
```

### 3. Update Environment Configuration

```bash
rad env update default \
  --azure-subscription-id $SUBSCRIPTION_ID \
  --azure-resource-group dapr-picture-rg
```

## Deploy Application

### 1. Update Parameters

Edit `parameters-aci.json` with your specific values:

```json
{
  "parameters": {
    "aciResourceGroup": {
      "value": "/subscriptions/<your-subscription-id>/resourceGroups/dapr-picture-aci-rg"
    },
    "managedIdentityId": {
      "value": "/subscriptions/<your-subscription-id>/resourceGroups/dapr-picture-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/dapr-picture-identity"
    }
  }
}
```

### 2. Deploy the Application

```bash
rad run app-aci.bicep --parameters @parameters-aci.json
```

### 3. Verify Deployment

Check the status of your deployment:

```bash
# List applications
rad app list

# Check container status
rad container list --application <app-name>

# View logs
rad container logs <container-name> --application <app-name>
```

## Access the Application

The application will be accessible through the gateway URL, which will be displayed in the deployment output. The URL format will be:

```
https://dapr-picture-analysis.<region>.azurecontainer.io
```

## Key Differences from Kubernetes Deployment

1. **Environment Configuration**: Uses ACI compute instead of Kubernetes
2. **Dapr Components**: Configured as Radius resources instead of Kubernetes resources
3. **Networking**: Uses Azure Container Instance networking with a gateway for external access
4. **Scaling**: Manual scaling through container replicas (no auto-scaling)
5. **Storage**: Direct Azure storage integration without Kubernetes persistent volumes

## Troubleshooting

### Common Issues

1. **Permission Errors**: Ensure the managed identity has proper roles assigned
2. **Image Pull Errors**: Verify container registry access is configured
3. **Dapr Component Issues**: Check that Azure services (Service Bus, Key Vault) are properly configured
4. **Network Issues**: Verify that the gateway configuration matches your desired external access

### Debugging Commands

```bash
# Check environment status
rad env show

# View container logs
rad container logs <container-name>

# Check Dapr component status
rad recipe list
```

## Clean Up

To remove all resources:

```bash
rad app delete <app-name>
az group delete --name dapr-picture-rg --yes --no-wait
az group delete --name dapr-picture-aci-rg --yes --no-wait
```