#!/usr/bin/env bash
# One-time setup of Google Cloud for the end-to-end suite. Run it once
# yourself, in Cloud Shell or a shell signed in as the project's Owner
# (docs/cloud-setup.md#google-cloud). No key is made:
#
#   cloud/gcp/bootstrap.sh PROJECT_ID [REGION]
#
# It enables the APIs the suite uses, makes a service account with only the
# roles it needs, and a Workload Identity pool and provider that only this
# repository's cloud-e2e environment can use. It prints the values to store
# as secrets. Add a budget in the console (Billing > Budgets & alerts).
set -euo pipefail
project="${1:?usage: bootstrap.sh PROJECT_ID [REGION]}"
region="${2:-us-central1}"
repo="ZanattaMichael/meridian-core-intergration-testing"
environment="cloud-e2e"
sa="meridian-e2e"
pool="github"
provider="meridian-e2e"

gcloud config set project "$project" >/dev/null
number="$(gcloud projects describe "$project" --format='value(projectNumber)')"

gcloud services enable compute.googleapis.com storage.googleapis.com cloudasset.googleapis.com \
  iamcredentials.googleapis.com sts.googleapis.com cloudresourcemanager.googleapis.com \
  iap.googleapis.com
# The services tier: Cloud Functions (built by Cloud Build, run on Cloud Run),
# Artifact Registry, Pub/Sub, Secret Manager, BigQuery, Logging.
gcloud services enable cloudfunctions.googleapis.com cloudbuild.googleapis.com run.googleapis.com \
  artifactregistry.googleapis.com pubsub.googleapis.com secretmanager.googleapis.com \
  bigquery.googleapis.com logging.googleapis.com eventarc.googleapis.com

gcloud iam service-accounts describe "$sa@$project.iam.gserviceaccount.com" >/dev/null 2>&1 ||
  gcloud iam service-accounts create "$sa" --display-name "meridian end-to-end suite"
email="$sa@$project.iam.gserviceaccount.com"

for role in roles/compute.networkAdmin roles/compute.securityAdmin roles/compute.instanceAdmin.v1 \
            roles/storage.admin roles/cloudasset.viewer roles/serviceusage.serviceUsageConsumer \
            roles/iap.tunnelResourceAccessor \
            roles/cloudfunctions.developer roles/run.admin roles/artifactregistry.admin \
            roles/pubsub.admin roles/secretmanager.admin roles/bigquery.dataOwner roles/logging.configWriter; do
  gcloud projects add-iam-policy-binding "$project" --member "serviceAccount:$email" --role "$role" \
    --condition=None >/dev/null
done
# A VM runs as the project's default compute service account; let the suite attach it.
gcloud iam service-accounts add-iam-policy-binding "$number-compute@developer.gserviceaccount.com" \
  --member "serviceAccount:$email" --role roles/iam.serviceAccountUser >/dev/null 2>&1 || true
# The services tier calls its own Cloud Function and Cloud Run service with an
# ID token for this account, which it mints for itself.
gcloud iam service-accounts add-iam-policy-binding "$email" \
  --member "serviceAccount:$email" --role roles/iam.serviceAccountOpenIdTokenCreator >/dev/null
# Cloud Build builds a function's code as the default compute account (new projects).
gcloud projects add-iam-policy-binding "$project" --member "serviceAccount:$number-compute@developer.gserviceaccount.com" \
  --role roles/cloudbuild.builds.builder --condition=None >/dev/null

gcloud iam workload-identity-pools describe "$pool" --location global >/dev/null 2>&1 ||
  gcloud iam workload-identity-pools create "$pool" --location global --display-name "GitHub Actions"
gcloud iam workload-identity-pools providers describe "$provider" --location global \
  --workload-identity-pool "$pool" >/dev/null 2>&1 ||
  gcloud iam workload-identity-pools providers create-oidc "$provider" --location global \
    --workload-identity-pool "$pool" --issuer-uri https://token.actions.githubusercontent.com \
    --attribute-mapping 'google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.environment=assertion.environment' \
    --attribute-condition "assertion.repository == '$repo' && assertion.environment == '$environment'"

gcloud iam service-accounts add-iam-policy-binding "$email" --role roles/iam.workloadIdentityUser \
  --member "principalSet://iam.googleapis.com/projects/$number/locations/global/workloadIdentityPools/$pool/attribute.repository/$repo" >/dev/null

cat <<OUT

Store these as secrets of the GitHub environment $environment:
  GCP_WORKLOAD_IDENTITY_PROVIDER  projects/$number/locations/global/workloadIdentityPools/$pool/providers/$provider
  GCP_SERVICE_ACCOUNT             $email
  GCP_PROJECT_ID                  $project
  GCP_REGION                      $region

Free e2-micro hours apply in us-west1, us-central1 and us-east1 only.
OUT
