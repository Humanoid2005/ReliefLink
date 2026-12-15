// ReliefLink CI/CD: check out, run every test, run the security checks, build, scan and push the
// Docker images, deploy them to Kubernetes with Ansible, then test the running deployment
// (end-to-end and k6 suites, OWASP ZAP).
//
// Jenkins credentials (Manage Jenkins → Credentials):
//   relieflink-dockerhub  Username with password: iharshsinha + a Docker Hub access token
//   sonar-token         Secret text: a SonarQube token      (only when SONAR is ticked)
//   relieflink-dev-vault  Secret file: the encrypted ReliefLink development vault
//   ansible-vault-pass    Secret file: the password for the development vault
//   jenkins-gmail-smtp    Username with password: Gmail address and app password
def deployReliefLink() {
    withCredentials([file(credentialsId: 'relieflink-dev-vault', variable: 'RELIEFLINK_VAULT_FILE'),
                     file(credentialsId: 'ansible-vault-pass', variable: 'ANSIBLE_VAULT_PASSWORD_FILE')]) {
        dir('deploy/ansible') {
            sh '''
                test "$(kubectl config current-context)" = "$MINIKUBE_PROFILE"
                export ANSIBLE_PYTHON_INTERPRETER="$RELIEFLINK_ANSIBLE/bin/python"
                "$RELIEFLINK_ANSIBLE/bin/ansible-playbook" deploy.yml \
                    -e "image_registry=$REGISTRY" \
                    -e "image_tag=$IMAGE_TAG" \
                    -e "relieflink_vault_file=$RELIEFLINK_VAULT_FILE"
            '''
        }
    }
}

pipeline {
    agent any

    options {
        skipDefaultCheckout(true) // the Checkout stage does it, so it shows in the stage view
        timestamps()
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '10'))
        timeout(time: 90, unit: 'MINUTES')
    }

    triggers {
        githubPush()
    }

    parameters {
        booleanParam(name: 'RUN_TESTS', defaultValue: true,
                description: 'Run unit and integration tests and verify deployments in disposable Minikube')
        booleanParam(name: 'SONAR', defaultValue: true,
                description: 'Run coverage tests and enforce the SonarQube quality gates')
        booleanParam(name: 'PUSH_IMAGES', defaultValue: true,
                description: 'Push the images to Docker Hub')
        booleanParam(name: 'DEPLOY', defaultValue: true,
                description: 'Deploy the pushed images to Kubernetes')
    }

    environment {
        REGISTRY = 'iharshsinha'
        MINIKUBE_PROFILE = 'relieflink-ci'
        IMAGE_TAG = "${env.BUILD_NUMBER}"
        APP_HOST = 'relieflink.local' // app_host in deploy/ansible/group_vars/all.yml
    }

    stages {
        stage('Configure Mac build tools') {
            steps {
                script {
                    def nodeBin = sh(returnStdout: true, script: '''#!/bin/bash
                        set -e
                        source "$HOME/.nvm/nvm.sh" --no-use
                        dirname "$(nvm which 22)"
                    ''').trim()
                    env.JAVA_HOME = '/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home'
                    env.PATH = "${env.JAVA_HOME}/bin:${nodeBin}:/opt/homebrew/bin:/usr/local/bin:${env.PATH}"
                }
                sh '''
                    git --version
                    bash --version
                    go version
                    mvn --version
                    node --version
                    npm --version
                    docker info --format '{{.ServerVersion}}'
                '''
            }
        }

        stage('Checkout') {
            steps {
                checkout scm
                sh 'git log -1 --format="Building %h: %s (%an)"'
            }
        }

        // Every test that needs no running system: unit tests, the Go HTTP tests (tests/) and the
        // Spring Boot integration tests. Their coverage feeds SonarQube when enabled.
        stage('Test') {
            when { expression { params.RUN_TESTS || params.SONAR } }
            parallel {
                stage('Go') {
                    steps {
                        sh 'tests/run-tests.sh go'
                    }
                }
                // The Spring services in two lanes of two: four Maven builds at once, next to the
                // running cluster and SonarQube, push a 16 GB machine into swap.
                stage('Resource + Request Service') {
                    steps {
                        sh 'tests/run-tests.sh java resource-service request-service'
                    }
                }
                stage('Matching + Notification Service') {
                    steps {
                        sh 'tests/run-tests.sh java matching-service notification-service'
                    }
                }
                stage('Client') {
                    steps {
                        dir('client') {
                            sh 'npm ci --no-audit --no-fund'
                        }
                        sh 'tests/run-tests.sh client'
                    }
                }
            }
        }

        stage('Security scans') {
            parallel {
                stage('Go: gosec, govulncheck') {
                    steps {
                        sh 'secops/scan.sh go'
                    }
                }
                stage('Client: npm audit') {
                    steps {
                        sh 'secops/scan.sh client'
                    }
                }
            }
        }

        stage('SonarQube quality gates') {
            when { expression { params.SONAR } }
            steps {
                withCredentials([string(credentialsId: 'sonar-token', variable: 'SONAR_TOKEN')]) {
                    sh '''
                        docker compose -f local-setup/infra.compose.yml --profile secops up -d --wait sonarqube
                        secops/scan.sh sonar
                    '''
                }
            }
        }

        // Four lanes, each building its images one after another. The Spring images compile
        // with Maven inside Docker, so they go two per lane, as in the Test stage.
        stage('Build images') {
            environment {
                DOCKER_DEFAULT_PLATFORM = 'linux/arm64'
            }
            parallel {
                stage('Images: Coordinator, Storage node') {
                    steps {
                        sh 'deploy/images.sh build "$IMAGE_TAG" coordinator storage-node'
                    }
                }
                stage('Images: Resource, Request') {
                    steps {
                        sh 'deploy/images.sh build "$IMAGE_TAG" resource-service request-service'
                    }
                }
                stage('Images: Matching, Notification') {
                    steps {
                        sh 'deploy/images.sh build "$IMAGE_TAG" matching-service notification-service'
                    }
                }
                stage('Images: Client') {
                    steps {
                        sh 'deploy/images.sh build "$IMAGE_TAG" client'
                    }
                }
            }
        }

        stage('Scan images (Trivy)') {
            steps {
                sh 'deploy/images.sh scan "$IMAGE_TAG"'
            }
        }

        stage('Push images') {
            when { expression { params.PUSH_IMAGES } }
            steps {
                withCredentials([usernamePassword(credentialsId: 'relieflink-dockerhub',
                        usernameVariable: 'DOCKER_USER', passwordVariable: 'DOCKER_TOKEN')]) {
                    sh '''
                        DOCKER_HOST=${DOCKER_HOST:-$(docker context inspect --format '{{.Endpoints.docker.Host}}')}
                        export DOCKER_HOST
                        unset DOCKER_CONTEXT
                        export DOCKER_CONFIG
                        DOCKER_CONFIG=$(mktemp -d)
                        trap 'rm -f -- "$DOCKER_CONFIG/config.json"; rmdir "$DOCKER_CONFIG"' EXIT
                        echo '{"auths":{"https://index.docker.io/v1/":{}}}' > "$DOCKER_CONFIG/config.json"
                        echo "$DOCKER_TOKEN" | docker login -u "$DOCKER_USER" --password-stdin
                        deploy/images.sh push "$IMAGE_TAG"
                    '''
                }
            }
        }

        stage('Prepare deployment tools') {
            when { expression { params.PUSH_IMAGES && params.DEPLOY } }
            steps {
                script {
                    env.RELIEFLINK_CI_DIR = pwd(tmp: true)
                    env.KUBECONFIG = "${env.RELIEFLINK_CI_DIR}/minikube-kubeconfig"
                    env.RELIEFLINK_ANSIBLE = "${env.RELIEFLINK_CI_DIR}/ansible"
                    env.ANSIBLE_COLLECTIONS_PATH = "${env.RELIEFLINK_CI_DIR}/ansible-collections"
                }
                sh '''
                    mkdir -p "$(dirname "$KUBECONFIG")"
                    if [ "$RUN_TESTS" = true ]; then k6 version; fi
                    python3 -m venv "$RELIEFLINK_ANSIBLE"
                    "$RELIEFLINK_ANSIBLE/bin/python" -m pip install ansible-core==2.22.1 kubernetes==37.0.3 PyYAML==6.0.5 jsonpatch==1.49
                    "$RELIEFLINK_ANSIBLE/bin/ansible-galaxy" collection install kubernetes.core:7.0.0 -p "$ANSIBLE_COLLECTIONS_PATH"
                '''
            }
        }

        stage('Verify in disposable Minikube') {
            when { expression { params.RUN_TESTS && params.PUSH_IMAGES && params.DEPLOY } }
            environment {
                MINIKUBE_PROFILE = "relieflink-test-${env.BUILD_NUMBER}"
                KUBECONFIG = "${env.RELIEFLINK_CI_DIR}/${env.BUILD_NUMBER}-test-kubeconfig"
            }
            stages {
                stage('Start test cluster') {
                    steps {
                        sh 'bash deploy/start-minikube.sh'
                    }
                }
                stage('Deploy test cluster') {
                    steps {
                        script { deployReliefLink() }
                    }
                }
                stage('Test the deployment (e2e, k6)') {
                    steps {
                        sh '''
                            test "$(kubectl config current-context)" = "relieflink-test-$BUILD_NUMBER"
                            tests/run-cluster-tests.sh
                        '''
                    }
                }
                stage('OWASP ZAP scan') {
                    steps {
                        sh '''
                            NODE_IP=$(minikube -p "$MINIKUBE_PROFILE" ip)
                            ZAP_TARGET="http://$APP_HOST" \
                            ZAP_DOCKER_ARGS="--network $MINIKUBE_PROFILE --add-host $APP_HOST:$NODE_IP" \
                                secops/scan.sh zap
                        '''
                    }
                }
            }
            post {
                cleanup {
                    sh '''
                        KUBECONFIG="$RELIEFLINK_CI_DIR/$BUILD_NUMBER-test-kubeconfig" \
                            minikube -p "relieflink-test-$BUILD_NUMBER" delete
                    '''
                }
            }
        }

        stage('Deploy ReliefLink') {
            when { expression { params.PUSH_IMAGES && params.DEPLOY } }
            steps {
                sh 'bash deploy/start-minikube.sh'
                script { deployReliefLink() }
            }
        }

        stage('Open ReliefLink, Grafana and Prometheus') {
            when { expression { params.PUSH_IMAGES && params.DEPLOY } }
            steps {
                sh 'bash deploy/forward-client.sh "$RELIEFLINK_CI_DIR"'
            }
        }
    }

    post {
        always {
            script {
                if (params.RUN_TESTS || params.SONAR) {
                    junit allowEmptyResults: true, testResults: '*/target/surefire-reports/*.xml'
                }
            }
            archiveArtifacts allowEmptyArchive: true, artifacts: 'secops/reports/**'
            sh 'deploy/images.sh clean "$IMAGE_TAG" || true'
        }
        cleanup {
            script {
                def result = currentBuild.currentResult
                if (result in ['SUCCESS', 'FAILURE']) {
                    def deployed = result == 'SUCCESS' && params.PUSH_IMAGES && params.DEPLOY
                    catchError(buildResult: 'SUCCESS', catchInterruptions: false,
                            message: 'Could not send the ReliefLink build email') {
                        withCredentials([usernamePassword(credentialsId: 'jenkins-gmail-smtp',
                                usernameVariable: 'SMTP_USER', passwordVariable: 'SMTP_PASSWORD')]) {
                            withEnv(["RELIEFLINK_BUILD_RESULT=${result}", "RELIEFLINK_DEPLOYED=${deployed}"]) {
                                // Keep the mailer available even when SCM checkout fails.
                                sh(label: 'Send build email', script: '''
                                    |/opt/homebrew/bin/python3 - <<'PY'
                                    |import os
                                    |import smtplib
                                    |import ssl
                                    |from email.message import EmailMessage
                                    |
                                    |address = os.environ["SMTP_USER"]
                                    |build = os.environ["BUILD_NUMBER"]
                                    |result = os.environ["RELIEFLINK_BUILD_RESULT"]
                                    |console_url = os.environ["BUILD_URL"].rstrip("/") + "/console"
                                    |
                                    |message = EmailMessage()
                                    |message["From"] = address
                                    |message["To"] = address
                                    |message["Subject"] = f"ReliefLink build #{build}: {result}"
                                    |body = [f"ReliefLink build #{build} finished with status {result}.",
                                    |        f"Jenkins console: {console_url}"]
                                    |if os.environ["RELIEFLINK_DEPLOYED"] == "true":
                                    |    body.extend([
                                    |        "ReliefLink on the Jenkins Mac: http://localhost:8088",
                                    |        "Grafana: http://localhost:3000",
                                    |        "Prometheus: http://localhost:9090",
                                    |    ])
                                    |message.set_content("\\n".join(body))
                                    |
                                    |with smtplib.SMTP_SSL("smtp.gmail.com", 465, context=ssl.create_default_context(),
                                    |                      timeout=20) as smtp:
                                    |    smtp.login(address, os.environ["SMTP_PASSWORD"])
                                    |    smtp.send_message(message)
                                    |PY
                                '''.stripMargin())
                            }
                        }
                    }
                }
            }
        }
    }
}
