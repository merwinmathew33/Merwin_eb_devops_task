# Written Answers

## Q1. Zero-downtime migration from `ingress-nginx` (40 Ingress objects) to Gateway API
**Note**: - I dont have experience in working in Kubernetes Gateway API. I Have hands-on experinece only working with Ingress. 

As of now official support for `ingress-nginx` is over, We need to migratete to another type of services(API-Gateway), I would follow below steps.

- **UAT Testing:** Create one configuration file for Gateway Api with all features present in Ingress. Deploy one service also and test if traffic is routing to the service as expected. If its working fine, then create all remaining confgiurations and deploy all services in the uat servers.

- **End to End testing:** Automated unit and functional testing will be executed and its output is reviewed If htere is no issues, we will start the process to deploy in production.

- **Canary deployment:** Will start to deply the new traffic routing tool(Gateway API) to least priority services and redirect customer traffic, watching 4xx/5xx rates, p95 latency, and upstream timeouts. Keep `ingress-nginx` warm so rollback is a single DNS revert. Keep `ingress-nginx` warm so rollback is a single DNS revert

- **Decommission last:** After a fully deploying the API Gateway and no issues in telemetry metrics  , remove old Ingresses and uninstall the controller.

