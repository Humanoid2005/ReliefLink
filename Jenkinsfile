// ReliefLink CI/CD: check out, run every test, run the security checks, build, scan and push the
// Docker images, deploy them to Kubernetes with Ansible, then test the running deployment
// (end-to-end and k6 suites, OWASP ZAP). Runs on a Linux Jenkins agent with Docker (and buildx),
// Go, Java 21, Maven, Node, Python 3, kubectl, minikube and k6; the jenkins user must be in the
// docker group.
//
// Only what changed is rebuilt: a service whose folder is unchanged since the last successful
// build skips its tests, scans and image build, and its image from that build is reused under
// this build's tag (deploy/images.sh retag), so the deployment still uses one tag for all seven.
// BUILD_ALL rebuilds everything.
//
// Secrets: the app's own (JWT key, internal token, database and broker passwords) are in the
// encrypted Ansible vault deploy/ansible/secrets.yml in this repository, so Jenkins only holds
// the vault's password and the tokens for outside services (Manage Jenkins → Credentials):
//   ansible-vault-pass  secret file credential holding the vault's password file
//   dockerhub           username/password credential holding the Docker Hub account and its access token
//   sonar-token         secret text credential holding a SonarQube token (only when SONAR is ticked)
// The build email is optional: set EMAIL_CREDENTIALS to a username/password credential holding a
// Gmail address and its app password. The Docker Hub and email credential ids are parameters.

// The seven images, in build order, and their source folders (as in deploy/images.sh).
def allImages() {
    return ['coordinator', 'storage-node', 'resource-service', 'request-service',
            'matching-service', 'notification-service', 'client']
}

def folderOf(String image) {
    return image == 'coordinator' ? 'storage-coordinator-service' : image
}

// Which of these images this build builds (and tests and scans), in the given order.
def changedImages(List<String> images) {
    def changed = (env.CHANGED_IMAGES ?: '').tokenize()
    return images.findAll { changed.contains(it) }
}

def anyChanged(List<String> images) {
    return !changedImages(images).isEmpty()
}

def changedFolders(List<String> images) {
    return changedImages(images).collect { folderOf(it) }.join(' ')
}

// Deploys with the vault in the repository (deploy/ansible/secrets.yml), opened with the
// password from Jenkins.
def deployReliefLink() {
    withCredentials([file(credentialsId: 'ansible-vault-pass', variable: 'ANSIBLE_VAULT_PASSWORD_FILE')]) {
        dir('deploy/ansible') {
            sh '''
                test "$(kubectl config current-context)" = "$MINIKUBE_PROFILE"
                export ANSIBLE_PYTHON_INTERPRETER="$RELIEFLINK_ANSIBLE/bin/python"
                "$RELIEFLINK_ANSIBLE/bin/ansible-playbook" deploy.yml \
                    -e "image_registry=$REGISTRY" \
                    -e "image_tag=$IMAGE_TAG" \
                    -e "app_host=$APP_HOST"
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
        string(name: 'DOCKERHUB_USER', defaultValue: 'humanoid2005',
                description: 'Docker Hub account the images are pushed to and deployed from')
        string(name: 'DOCKERHUB_CREDENTIALS', defaultValue: 'dockerhub',
                description: 'Id of the Jenkins "username with password" credential for that account')
        string(name: 'IMAGE_PLATFORM', defaultValue: 'linux/amd64',
                description: 'Platform the images are built for; must match the Minikube node')
        string(name: 'TOOLS_PATH', defaultValue: '/snap/bin:/usr/local/go/bin:/usr/local/bin',
                description: 'Folders put in front of PATH: where Go, k6, kubectl and minikube are installed')
        string(name: 'MINIKUBE_PROFILE', defaultValue: 'relieflink-ci',
                description: 'Minikube profile of the long-running cluster')
        string(name: 'APP_HOST', defaultValue: 'relieflink.local',
                description: 'Host name the Ingress serves the app on (Grafana and Prometheus on grafana. and prometheus. in front of it)')
        string(name: 'CLUSTER_IP', defaultValue: '192.168.200.10',
                description: 'Fixed IP of the long-running cluster, which /etc/hosts maps the host names to')
        string(name: 'EMAIL_CREDENTIALS', defaultValue: '',
                description: 'Id of a Jenkins "username with password" credential for Gmail SMTP (empty: no build email)')
        string(name: 'NOTIFY_EMAIL', defaultValue: '',
                description: 'Who gets the build email (empty: the Gmail account itself)')
        booleanParam(name: 'BUILD_ALL', defaultValue: false,
                description: 'Test, scan and build every service, not only those changed since the last successful build')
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
        // The fallbacks cover the very first run, before Jenkins has read the parameters.
        REGISTRY = "${params.DOCKERHUB_USER ?: 'humanoid2005'}"
        MINIKUBE_PROFILE = "${params.MINIKUBE_PROFILE ?: 'relieflink-ci'}"
        APP_HOST = "${params.APP_HOST ?: 'relieflink.local'}"
        CLUSTER_IP = "${params.CLUSTER_IP ?: '192.168.200.10'}"
        IMAGE_TAG = "${env.BUILD_NUMBER}"
    }

    stages {
        stage('Check build tools') {
            steps {
                script {
                    env.PATH = "${params.TOOLS_PATH ?: '/snap/bin:/usr/local/go/bin:/usr/local/bin'}:${env.PATH}"
                }
                sh '''
                    git --version
                    go version
                    java -version
                    mvn --version
                    node --version
                    npm --version
                    python3 --version
                    docker info --format '{{.ServerVersion}}'
                    docker buildx version
                '''
            }
        }

        stage('Checkout') {
            steps {
                script {
                    def scmVars = checkout scm
                    // Changes are counted from the last successful build, whose images are reused.
                    def lastGood = currentBuild.previousSuccessfulBuild
                    env.BASE_TAG = lastGood ? "${lastGood.number}" : ''
                    env.BASE_COMMIT = (params.BUILD_ALL || !env.BASE_TAG) ? '' : (scmVars.GIT_PREVIOUS_SUCCESSFUL_COMMIT ?: '')
                }
                sh 'git log -1 --format="Building %h: %s (%an)"'
            }
        }

        stage('Detect changed services') {
            steps {
                script {
                    // Images are only reused from Docker Hub when this build pushes, so only then
                    // does each unchanged one have to be there.
                    env.REUSE_CHECK_TAG = params.PUSH_IMAGES == false ? '' : env.BASE_TAG
                    env.CHANGED_IMAGES = sh(returnStdout: true,
                            script: 'deploy/images.sh changed "$BASE_COMMIT" "$REUSE_CHECK_TAG"').trim()
                    def changed = env.CHANGED_IMAGES.tokenize()
                    env.REUSED_IMAGES = allImages().findAll { !changed.contains(it) }.join(' ')
                    echo "Building: ${env.CHANGED_IMAGES ?: 'nothing'}"
                    echo "Reusing from build ${env.BASE_TAG ?: '-'}: ${env.REUSED_IMAGES ?: 'nothing'}"
                    currentBuild.description = "built: ${env.CHANGED_IMAGES ?: 'none'}"
                }
            }
        }

        // Every test that needs no running system: unit tests, the Go HTTP tests (tests/) and the
        // Spring Boot integration tests, for the changed services. Their coverage feeds SonarQube.
        stage('Test') {
            when { expression { (params.RUN_TESTS || params.SONAR) && anyChanged(allImages()) } }
            parallel {
                stage('Go') {
                    when { expression { anyChanged(['coordinator', 'storage-node']) } }
                    steps {
                        sh "tests/run-tests.sh go ${changedFolders(['coordinator', 'storage-node'])}"
                    }
                }
                // The Spring services in two lanes of two: four Maven builds at once, next to the
                // running cluster and SonarQube, push a 16 GB machine into swap.
                stage('Resource + Request Service') {
                    when { expression { anyChanged(['resource-service', 'request-service']) } }
                    steps {
                        sh "tests/run-tests.sh java ${changedFolders(['resource-service', 'request-service'])}"
                    }
                }
                stage('Matching + Notification Service') {
                    when { expression { anyChanged(['matching-service', 'notification-service']) } }
                    steps {
                        sh "tests/run-tests.sh java ${changedFolders(['matching-service', 'notification-service'])}"
                    }
                }
                stage('Client') {
                    when { expression { anyChanged(['client']) } }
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
            when { expression { anyChanged(['coordinator', 'storage-node', 'client']) } }
            parallel {
                stage('Go: gosec, govulncheck') {
                    when { expression { anyChanged(['coordinator', 'storage-node']) } }
                    steps {
                        sh "secops/scan.sh go ${changedFolders(['coordinator', 'storage-node'])}"
                    }
                }
                stage('Client: npm audit') {
                    when { expression { anyChanged(['client']) } }
                    steps {
                        sh 'secops/scan.sh client'
                    }
                }
            }
        }

        stage('SonarQube quality gates') {
            when { expression { params.SONAR && anyChanged(allImages()) } }
            steps {
                withCredentials([string(credentialsId: 'sonar-token', variable: 'SONAR_TOKEN')]) {
                    sh """
                        docker compose -f local-setup/infra.compose.yml --profile secops up -d --wait sonarqube
                        secops/scan.sh sonar ${changedFolders(allImages())}
                    """
                }
            }
        }

        // Four lanes, each building its changed images one after another. The Spring images
        // compile with Maven inside Docker, so they go two per lane, as in the Test stage.
        stage('Build images') {
            when { expression { anyChanged(allImages()) } }
            environment {
                DOCKER_DEFAULT_PLATFORM = "${params.IMAGE_PLATFORM ?: 'linux/amd64'}"
            }
            parallel {
                stage('Images: Coordinator, Storage node') {
                    when { expression { anyChanged(['coordinator', 'storage-node']) } }
                    steps {
                        sh "deploy/images.sh build \"\$IMAGE_TAG\" ${changedImages(['coordinator', 'storage-node']).join(' ')}"
                    }
                }
                stage('Images: Resource, Request') {
                    when { expression { anyChanged(['resource-service', 'request-service']) } }
                    steps {
                        sh "deploy/images.sh build \"\$IMAGE_TAG\" ${changedImages(['resource-service', 'request-service']).join(' ')}"
                    }
                }
                stage('Images: Matching, Notification') {
                    when { expression { anyChanged(['matching-service', 'notification-service']) } }
                    steps {
                        sh "deploy/images.sh build \"\$IMAGE_TAG\" ${changedImages(['matching-service', 'notification-service']).join(' ')}"
                    }
                }
                stage('Images: Client') {
                    when { expression { anyChanged(['client']) } }
                    steps {
                        sh 'deploy/images.sh build "$IMAGE_TAG" client'
                    }
                }
            }
        }

        stage('Scan images (Trivy)') {
            when { expression { anyChanged(allImages()) } }
            steps {
                sh 'deploy/images.sh scan "$IMAGE_TAG" $CHANGED_IMAGES'
            }
        }

        // Pushes the images built here, and gives the reused ones this build's tag on Docker Hub.
        stage('Push images') {
            when { expression { params.PUSH_IMAGES } }
            steps {
                withCredentials([usernamePassword(credentialsId: params.DOCKERHUB_CREDENTIALS ?: 'dockerhub',
                        usernameVariable: 'DOCKER_USER', passwordVariable: 'DOCKER_TOKEN')]) {
                    sh '''
                        export DOCKER_CONFIG
                        DOCKER_CONFIG=$(mktemp -d)
                        trap 'rm -rf -- "$DOCKER_CONFIG"' EXIT
                        echo '{"auths":{"https://index.docker.io/v1/":{}}}' > "$DOCKER_CONFIG/config.json"
                        echo "$DOCKER_TOKEN" | docker login -u "$DOCKER_USER" --password-stdin
                        if [ -n "$CHANGED_IMAGES" ]; then
                            deploy/images.sh push "$IMAGE_TAG" $CHANGED_IMAGES
                        fi
                        if [ -n "$REUSED_IMAGES" ]; then
                            deploy/images.sh retag "$BASE_TAG" "$IMAGE_TAG" $REUSED_IMAGES
                        fi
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
                    kubectl version --client
                    minikube version
                    # The k6 snap's launcher refuses to run inside the Jenkins service (and stops
                    # this step), so use the binary inside the snap when there is one, as
                    # tests/k6/run-functional.sh does.
                    if [ "$RUN_TESTS" = true ]; then
                        if [ -x /snap/k6/current/bin/k6 ]; then /snap/k6/current/bin/k6 version; else k6 version; fi
                    fi
                    # ansible-core 2.21 is the newest line that runs on Python 3.12 (Ubuntu 24.04's)
                    python3 -m venv "$RELIEFLINK_ANSIBLE"
                    "$RELIEFLINK_ANSIBLE/bin/python" -m pip install ansible-core==2.21.7 kubernetes==37.0.3 PyYAML==6.0.5 jsonpatch==1.49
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
                sh 'MINIKUBE_STATIC_IP="$CLUSTER_IP" bash deploy/start-minikube.sh'
                script { deployReliefLink() }
            }
        }

        // The app is served at http://relieflink.local (and Grafana and Prometheus at grafana. and
        // prometheus.relieflink.local) by the cluster's Ingress, at the fixed CLUSTER_IP.
        stage('Check ReliefLink on relieflink.local') {
            when { expression { params.PUSH_IMAGES && params.DEPLOY } }
            steps {
                sh 'bash deploy/check-ingress.sh'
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
                // No email credential set: no email.
                if (params.EMAIL_CREDENTIALS && result in ['SUCCESS', 'FAILURE']) {
                    def deployed = result == 'SUCCESS' && params.PUSH_IMAGES && params.DEPLOY
                    catchError(buildResult: 'SUCCESS', catchInterruptions: false,
                            message: 'Could not send the ReliefLink build email') {
                        withCredentials([usernamePassword(credentialsId: params.EMAIL_CREDENTIALS,
                                usernameVariable: 'SMTP_USER', passwordVariable: 'SMTP_PASSWORD')]) {
                            withEnv(["RELIEFLINK_BUILD_RESULT=${result}", "RELIEFLINK_DEPLOYED=${deployed}",
                                     "RELIEFLINK_NOTIFY=${params.NOTIFY_EMAIL ?: ''}"]) {
                                // Keep the mailer available even when SCM checkout fails.
                                sh(label: 'Send build email', script: '''
                                    |python3 - <<'PY'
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
                                    |message["To"] = os.environ.get("RELIEFLINK_NOTIFY") or address
                                    |message["Subject"] = f"ReliefLink build #{build}: {result}"
                                    |body = [f"ReliefLink build #{build} finished with status {result}.",
                                    |        f"Jenkins console: {console_url}",
                                    |        f"Images built: {os.environ.get('CHANGED_IMAGES') or 'none'}"]
                                    |if os.environ["RELIEFLINK_DEPLOYED"] == "true":
                                    |    host = os.environ["APP_HOST"]
                                    |    body.extend([
                                    |        f"ReliefLink: http://{host}",
                                    |        f"Grafana: http://grafana.{host}",
                                    |        f"Prometheus: http://prometheus.{host}",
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
