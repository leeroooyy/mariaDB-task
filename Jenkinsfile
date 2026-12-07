def templates() {
    return [
        debian : 'Amazon/linux/mariadb/debian.pkr.hcl',
        fedora : 'Amazon/linux/mariadb/fedora.pkr.hcl',
        windows: 'Amazon/windows/mariadb/windows.pkr.hcl',
    ]
}

def selectedTemplates() {
    return templates().findAll { name, path -> params.TARGET == 'all' || params.TARGET == name }
}

def withPackerCreds(Closure body) {
    withCredentials([
        usernamePassword(credentialsId: 'aws-packer',
                         usernameVariable: 'PKR_VAR_access_key',
                         passwordVariable: 'PKR_VAR_secret_key'),
        string(credentialsId: 'mariadb-app-password',   variable: 'PKR_VAR_db_app_password'),
        string(credentialsId: 'mariadb-root-password',  variable: 'PKR_VAR_db_root_password'),
        string(credentialsId: 'windows-build-password', variable: 'PKR_VAR_winrm_password'),
    ]) {
        body()
    }
}

def runPacker(String path, String command) {
    def folder = path.substring(0, path.lastIndexOf('/'))
    def file   = path.substring(path.lastIndexOf('/') + 1)
    dir(folder) {
        withPackerCreds {
            sh """#!/bin/bash
                set -euo pipefail
                packer ${command} ${file}
            """
        }
    }
}

def packerBuild(String name) {
    def path   = templates()[name]
    def folder = path.substring(0, path.lastIndexOf('/'))
    def file   = path.substring(path.lastIndexOf('/') + 1)
    dir(folder) {
        withPackerCreds {
            sh """#!/bin/bash
                set -euo pipefail
                packer build -color=false -timestamp-ui ${file} 2>&1 | tee "\${WORKSPACE}/logs/${name}.log"
            """
        }
    }
}

pipeline {
    agent any

    parameters {
        choice(name: 'TARGET', choices: ['all', 'debian', 'fedora', 'windows'], description: 'Які образи збирати')
        booleanParam(name: 'PUSH_TO_GITHUB', defaultValue: true, description: 'Комітити builds/ і робити push')
    }

    options {
        skipDefaultCheckout()
        timestamps()
        timeout(time: 4, unit: 'HOURS')
        disableConcurrentBuilds()
    }

    environment {
        CHECKPOINT_DISABLE = '1'
    }

    stages {
        stage('Checkout') {
            steps {
                script {
                    def scmVars = checkout scm
                    env.REPO_URL = scmVars.GIT_URL
                }
                sh 'git log -1 --oneline && packer version && rm -rf logs && mkdir -p logs'
            }
        }

        stage('Packer init') {
            steps {
                script {
                    selectedTemplates().each { name, path -> runPacker(path, 'init') }
                }
            }
        }

        stage('Validate') {
            steps {
                script {
                    selectedTemplates().each { name, path ->
                        catchError(buildResult: 'SUCCESS', stageResult: 'SUCCESS') {
                            runPacker(path, 'fmt -check -diff')
                        }
                        runPacker(path, 'validate')
                    }
                }
            }
        }

        stage('Build') {
            failFast false
            parallel {
                stage('Debian') {
                    when { expression { params.TARGET in ['all', 'debian'] } }
                    steps { script { packerBuild('debian') } }
                }
                stage('Fedora') {
                    when { expression { params.TARGET in ['all', 'fedora'] } }
                    steps { script { packerBuild('fedora') } }
                }
                stage('Windows Server') {
                    when { expression { params.TARGET in ['all', 'windows'] } }
                    steps { script { packerBuild('windows') } }
                }
            }
        }

        stage('Copy to builds/') {
            steps {
                sh '''#!/bin/bash
                    set -euo pipefail
                    shopt -s nullglob
                    mkdir -p builds/logs
                    for f in logs/*.log; do
                      name="$(basename "$f" .log)"
                      cp "$f" "builds/logs/build-${BUILD_NUMBER}-${name}.log"
                      ami="$(grep -oE 'eu-north-1: ami-[0-9a-f]+' "$f" | tail -1 | cut -d' ' -f2 || true)"
                      if [ -n "$ami" ]; then
                        printf '%s\\tbuild #%s\\t%s\\t%s\\n' "$(date '+%Y-%m-%d %H:%M')" "$BUILD_NUMBER" "$name" "$ami" \
                          | tee -a builds/ami-history.tsv
                      fi
                    done
                    ls -R builds
                '''
            }
        }

        stage('Push to GitHub') {
            when { expression { params.PUSH_TO_GITHUB } }
            steps {
                withCredentials([usernamePassword(credentialsId: 'github-token',
                                                  usernameVariable: 'GIT_USER',
                                                  passwordVariable: 'GIT_TOKEN')]) {
                    sh '''#!/bin/bash
                        set -euo pipefail
                        git config user.name  "Jenkins"
                        git config user.email "jenkins@localhost"
                        git add builds/
                        if git diff --cached --quiet; then
                          echo "Нових результатів немає"
                          exit 0
                        fi
                        git commit -m "Jenkins build #${BUILD_NUMBER}: AMI results and logs [skip ci]"
                        AUTH_URL="https://${GIT_USER}:${GIT_TOKEN}@${REPO_URL#https://}"
                        git fetch "$AUTH_URL" main
                        git rebase FETCH_HEAD
                        git push "$AUTH_URL" HEAD:main
                    '''
                }
            }
        }
    }

    post {
        always {
            archiveArtifacts artifacts: 'logs/*.log', allowEmptyArchive: true
        }
    }
}
