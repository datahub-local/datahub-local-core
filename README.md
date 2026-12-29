# DataHub.local - Core

Helmfile project for deploying core services of [**DataHub.local**](https://datahub-local.alvsanand.com/) via [ArgoCD](https://argo-cd.readthedocs.io/en/stable/)

## Usage

1. Create an ArgoCD Application

    ```bash
    kubectl apply -f - <<EOF
    apiVersion: argoproj.io/v1alpha1
    kind: ApplicationSet
    metadata:
      name: datahub-local-core
      namespace: automation
    spec:
      goTemplate: true
      goTemplateOptions: ["missingkey=error"]
      generators:
      - list:
          elements:
          - name: common
            ns: kube-system
          - name: other
            ns: other
          - name: monitoring
            ns: monitoring
          - name: security
            ns: security
          - name: data
            ns: data
          - name: automation
            ns: automation
          - name: media
            ns: media
      template:
        metadata:
          name: 'datahub-local-core-{{.name}}'
        spec:
          project: namespace-automation
          source:
            repoURL: https://github.com/datahub-local/datahub-local-core.git
            targetRevision: HEAD
            path: "releases/{{.name}}"
          destination:
            server: "https://kubernetes.default.svc"
            namespace: "{{.ns}}"
          syncPolicy:
            automated: {}
            syncOptions:
              - CreateNamespace=true
              - ServerSideApply=true
          ignoreDifferences:
          # KEDA owns the replica counts; without this ArgoCD shows drift and
          # resets the Deployment/StatefulSet to the value in values.
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-automation-n8n-worker"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "StatefulSet"
            name: "datahub-local-core-data-airflow-worker"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-data-open-webui"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-other-convertx"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-other-it-tools"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-other-mazanoke"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-other-omni-tools"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-other-stirling-pdf-stirling-pdf-chart"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-automation-kopia-nginx"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-automation-kopia-server-automation"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-automation-kopia-server-data"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-automation-kopia-server-media"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-automation-kopia-server-monitoring"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-automation-kopia-server-security"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-automation-vui-ui-deploy"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-data-garage-admin-proxy"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-data-redpanda-console"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-data-superset"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-media-musicgrabber"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "Deployment"
            name: "datahub-local-core-monitoring-headlamp"
            jsonPointers:
            - "/spec/replicas"
          - group: "apps"
            kind: "StatefulSet"
            jqPathExpressions:
            - ".spec.volumeClaimTemplates"
          - group: "sympozium.ai"
            kind: "Ensemble"
            jqPathExpressions:
            - ".spec.agentConfigs[]?.memory.maxSizeKB"
            - ".spec.agentConfigs[]?.schedule.firstTick"
          - group: "*"
            kind: "*"
            jqPathExpressions:
            - ".metadata.creationTimestamp"
            - ".spec.template.spec.containers[] | .resources | select(length==0)"
            - ".spec.template.spec.initContainers[] | .resources | select(length==0)"
            - ".spec.template.spec.hostUsers"
            - ".spec.template.metadata.creationTimestamp"
            - ".spec.jobTemplate.spec.template.metadata.creationTimestamp"
    EOF
    ```

2. Wait until the Application is deployed.

### Debugging

For debugging purposes, you can deploy the repository against a local cluster. For create it run:

1. Create a local K8s cluster.

    ```bash
    k3d cluster create -p "8443:443@loadbalancer" --agents 2
    ```

2. Deploy ArgoCD.

    ```bash
    cat > /tmp/atgocd.values.yaml <<EOF
    configs:
      params:
        server.insecure: true
        application.namespaces: "default,automation"
        server.disable.auth: true
      cmp:
        create: true
        plugins:
          helmfile:
            allowConcurrency: true
            discover:
              fileName: "helmfile.yaml.gotmpl"
            generate:
              command:
                - bash
                - "-c"
                - |
                  PARAMS=()

                  if [[ -v ARGOCD_APP_NAMESPACE ]]; then
                    PARAMS+=(-n \$ARGOCD_APP_NAMESPACE)
                  fi

                  if [[ -v ENV_NAME ]]; then
                    PARAMS+=(-e \$ENV_NAME)
                  elif [[ -v ARGOCD_ENV_ENV_NAME ]]; then
                    PARAMS+=(-e \$ARGOCD_ENV_ENV_NAME)
                  fi

                  PARAMS+=(template --include-crds -q)

                  helmfile "\${PARAMS[@]}"
            lockRepo: false
    repoServer:
      clusterRoleRules:
        enabled: true
      extraContainers:
        - name: helmfile
          image: ghcr.io/helmfile/helmfile:v0.163.1
          command: ["/var/run/argocd/argocd-cmp-server"]
          env:
            - name: HELM_CACHE_HOME
              value: /tmp/helm/cache
            - name: HELM_CONFIG_HOME
              value: /tmp/helm/config
            - name: HELMFILE_CACHE_HOME
              value: /tmp/helmfile/cache
            - name: HELMFILE_TEMPDIR
              value: /tmp/helmfile/tmp
          securityContext:
            runAsNonRoot: true
            runAsUser: 999
          volumeMounts:
            - mountPath: /var/run/argocd
              name: var-files
            - mountPath: /home/argocd/cmp-server/plugins
              name: plugins
            - mountPath: /home/argocd/cmp-server/config/plugin.yaml
              subPath: helmfile.yaml
              name: argocd-cmp-cm
            - mountPath: /tmp
              name: helmfile-tmp
      volumes:
        - name: argocd-cmp-cm
          configMap:
            name: argocd-cmp-cm
        - name: helmfile-tmp
          emptyDir: {}
    EOF

    helm repo add argo https://argoproj.github.io/argo-helm
    helm install -n automation --create-namespace argo-cd argo/argo-cd --version 6.7.17 --values /tmp/atgocd.values.yaml
    ```

3. Forward ArgoCD port and access [ArgoCD UI](http://localhost:8080).

    ```bash
    kubectl port-forward svc/argo-cd-argocd-server -n automation 8080:80
    ```

4. [Create](#usage) a Application for the repo.

5. Delete k8s cluster.

    ```bash
    k3d cluster delete
    ```

### Other commands
