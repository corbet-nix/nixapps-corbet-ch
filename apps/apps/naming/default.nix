# SPDX-License-Identifier: MIT OR Apache-2.0
# Private web front, Rust API and portless queue roles on an existing PostgreSQL.
# The recipe owns commands and wiring; the caller supplies capacity, models and secrets.
{ config, lib, ... }:
let
  cfg = config.nixapps.apps.naming;
  strOption =
    description:
    lib.mkOption {
      type = lib.types.str;
      inherit description;
    };
  # Exact environment names make the runtime contract visible without duplicating
  # a second naming convention. Every numeric setting is explicit and positive.
  settingsOption =
    names:
    lib.mkOption {
      type = lib.types.submodule {
        options = lib.genAttrs names (
          name:
          lib.mkOption {
            type = lib.types.ints.positive;
            description = "Value for NAMING_${name}.";
          }
        );
      };
      description = "Explicit resource and timing settings for this runtime role.";
    };
  env =
    settings: lib.mapAttrs' (name: value: lib.nameValuePair "NAMING_${name}" (toString value)) settings;
  databaseEnv = {
    NAMING_DATABASE_HOST = cfg.databaseHost;
    NAMING_DATABASE_PORT = toString cfg.databasePort;
    NAMING_DATABASE_NAME = cfg.databaseName;
    NAMING_DATABASE_USER = cfg.databaseUser;
  };
  databaseSecret = role: {
    secret = cfg.databaseSecretName;
    env.NAMING_DATABASE_PASSWORD = cfg.databasePasswordKey;
    containers = [
      role
      "migrate"
    ];
  };
  githubSecret = {
    secret = cfg.githubTokenSecretName;
    env.NAMING_GITHUB_TOKEN = cfg.githubTokenKey;
  };
  registrySecrets = lib.optionalAttrs (cfg.githubTokenSecretName != null) { github = githubSecret; };
  catalogueEnv = {
    NAMING_MODEL_CATALOG_JSON = builtins.toJSON cfg.modelCatalogue;
    NAMING_MODEL_PHASE_POLICY_JSON = builtins.toJSON cfg.modelPhasePolicy;
  };
  accountsEnabled = cfg.agentAccounts != [ ];
  accountEnv = {
    NAMING_AGENT_ACCOUNTS_JSON = builtins.toJSON cfg.agentAccounts;
  };
  accountSecret =
    role:
    lib.optionalAttrs accountsEnabled {
      account-queue = {
        secret = cfg.accountQueueSecretName;
        env.NAMING_ACCOUNT_QUEUE_KEY = "key";
        containers = [ role ];
      };
    };
  commonEnv = env cfg.queueSettings;
  admissionEnv = env cfg.admissionSettings;
  timedDatabaseEnv = databaseEnv // env cfg.databaseSettings;
  security = {
    runAsNonRoot = true;
    seccomp = "RuntimeDefault";
    allowPrivilegeEscalation = false;
    readOnlyRootFilesystem = true;
    capabilitiesDrop = [ "ALL" ];
  };
  runtime = {
    emptyDir = true;
    mountPath = "/tmp";
  };
  # The image's dedicated migrator owns schema mutation. Its transaction-level
  # advisory lock serializes simultaneous pod starts and checks every checksum.
  migration = role: {
    name = "migrate";
    image = cfg.workerImage;
    command = [ "/usr/local/bin/namer-migrate" ];
    env = databaseEnv // env cfg.migrationSettings;
    security = builtins.removeAttrs security [
      "runAsNonRoot"
      "seccomp"
    ];
    resources = config.nixk3s.apps.${role}.resources;
    mounts.runtime = [ { mountPath = "/tmp"; } ];
  };
  worker = role: command: {
    namespace = cfg.namespace;
    origin = "nixapps";
    identity = "naming-runtime";
    image = cfg.workerImage;
    command = [ "/usr/local/bin/${command}" ];
    scaling = "scale-to-zero";
    init = [ (migration role) ];
    inherit security;
    state.runtime = runtime;
  };
in
{
  options.nixapps.apps.naming = {
    enable = lib.mkEnableOption "the naming application";
    namespace = strOption "Kubernetes namespace for every naming workload.";
    webImage = strOption "Digest-pinned Svelte/nginx image.";
    workerImage = strOption "Digest-pinned image containing the Rust API, migration and queue binaries.";
    snapshotClaimName = strOption "Existing index claim; only the snapshot worker writes it.";
    databaseHost = strOption "Host of the existing PostgreSQL service.";
    databasePort = lib.mkOption {
      type = lib.types.port;
      default = 5432;
    };
    databaseName = lib.mkOption {
      type = lib.types.str;
      default = "naming";
    };
    databaseUser = lib.mkOption {
      type = lib.types.str;
      default = "naming";
    };
    databaseSecretName = strOption "Existing Secret containing the PostgreSQL password.";
    databasePasswordKey = lib.mkOption {
      type = lib.types.str;
      default = "password";
    };
    cursorSecretName = strOption "Secret containing the API cursor signing key.";
    cursorSecretKey = lib.mkOption {
      type = lib.types.str;
      default = "key";
    };
    agentAccounts = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [ ];
      description = "Native account definitions; runtime paths are inside the image, never credential values.";
    };
    accountQueueSecretName = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Secret containing the 32-byte hex key for temporary account-operation input.";
    };
    agentStateClaimName = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Writable application claim; native homes use its dedicated native-accounts subdirectory.";
    };
    githubTokenSecretName = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    githubTokenKey = lib.mkOption {
      type = lib.types.str;
      default = "token";
    };
    webSlot = lib.mkOption { type = lib.types.ints.between 1 254; };
    apiSlot = lib.mkOption { type = lib.types.ints.between 1 254; };
    allowedHosts = lib.mkOption { type = lib.types.listOf lib.types.str; };
    allowedOrigins = lib.mkOption { type = lib.types.listOf lib.types.str; };
    modelCatalogue = lib.mkOption {
      type = lib.types.attrs;
      description = "Operator model catalogue, serialized identically for API and model worker.";
    };
    modelPhasePolicy = lib.mkOption {
      type = lib.types.attrs;
      description = "Explicit deadline and token policy for every model phase.";
    };
    modelSecrets = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            secret = strOption "Existing application-scoped local serving-door Secret.";
            env = lib.mkOption { type = lib.types.attrsOf lib.types.str; };
          };
        }
      );
      default = { };
      description = "Only the model worker receives these local serving-door credentials.";
    };
    databaseSettings = settingsOption [
      "DB_STATEMENT_TIMEOUT_MS"
      "DB_LOCK_TIMEOUT_MS"
      "DB_IDLE_TIMEOUT_MS"
    ];
    queueSettings = settingsOption [
      "MODEL_QUEUE_CAPACITY"
      "WORK_QUEUE_CAPACITY"
      "PARTITION_EXECUTION_TIMEOUT_SECONDS"
    ];
    admissionSettings = settingsOption [
      "WORKER_MAX_CALIBRATION_PROBES"
      "WORKER_MAX_EXACT_CARDINALITY"
      "WORKER_MAX_PARTITIONS"
      "WORKER_MAX_PARTITION_CANDIDATES"
      "WORKER_MAX_RULE_EVALUATIONS_PER_PARTITION"
      "WORKER_MAX_REGISTRY_CHECKS_PER_PARTITION"
      "WORKER_MAX_REGISTRY_TARGETS"
    ];
    apiSettings = settingsOption [
      "DATABASE_POOL_SIZE"
      "CONTROL_HEARTBEAT_SECONDS"
      "HEARTBEAT_STALE_SECONDS"
      "FINAL_VERIFICATION_EXECUTION_TIMEOUT_SECONDS"
      "CHAT_CONTEXT_MESSAGES"
      "CHAT_CONTEXT_BYTES"
      "MAX_SYNCHRONOUS_MODEL_WAITERS"
    ];
    modelWorkerSettings = settingsOption [
      "MODEL_WORKER_POOL_SIZE"
      "SEMANTIC_BATCH_CANDIDATES"
      "SEMANTIC_BATCH_PAIRS"
      "RANKING_EXECUTION_TIMEOUT_SECONDS"
      "MODEL_WORKER_HEARTBEAT_SECONDS"
      "MODEL_WORKER_POLL_MILLISECONDS"
      "MODEL_WORKER_LEASE_SECONDS"
      "MODEL_WORKER_RETRY_DELAY_SECONDS"
      "MODEL_WORKER_PRIORITY_AGING_SECONDS"
      "MODEL_WORKER_INTERACTIVE_BURST"
      "MODEL_WORKER_MAX_ACTIVE_TOTAL"
      "MODEL_WORKER_MAX_ATTEMPTS"
    ];
    contractWorkerSettings = settingsOption [
      "WORKER_POLL_SECONDS"
      "WORKER_LEASE_SECONDS"
      "WORKER_MAX_ATTEMPTS"
      "WORKER_MAX_PARTITION_WORKING_SET_BYTES"
    ];
    snapshotWorkerSettings = settingsOption [
      "SNAPSHOT_WORKER_POLL_SECONDS"
      "SNAPSHOT_WORKER_LEASE_SECONDS"
      "SNAPSHOT_WORKER_MAX_ATTEMPTS"
      "SNAPSHOT_WORKER_TIMEOUT_SECONDS"
    ];
    revalidationWorkerSettings = settingsOption [
      "REGISTRY_REVALIDATION_WORKER_POLL_SECONDS"
      "REGISTRY_REVALIDATION_WORKER_LEASE_SECONDS"
      "REGISTRY_REVALIDATION_WORKER_MAX_ATTEMPTS"
      "REGISTRY_REVALIDATION_WORKER_TIMEOUT_SECONDS"
    ];
    migrationSettings = settingsOption [
      "MIGRATION_STATEMENT_TIMEOUT_MS"
      "MIGRATION_LOCK_TIMEOUT_MS"
    ];
  };

  config = lib.mkIf cfg.enable {
    applications.naming-api.assertions = [
      {
        assertion =
          !accountsEnabled || (cfg.accountQueueSecretName != null && cfg.agentStateClaimName != null);
        message = "naming native accounts require a queue secret and persistent application claim.";
      }
      {
        assertion = cfg.admissionSettings.WORKER_MAX_PARTITIONS <= cfg.queueSettings.WORK_QUEUE_CAPACITY;
        message = "naming partitions must fit the work queue.";
      }
      {
        assertion =
          cfg.apiSettings.CHAT_CONTEXT_MESSAGES <= 100 && cfg.apiSettings.CHAT_CONTEXT_BYTES <= 800000;
        message = "naming chat history exceeds the runtime bound.";
      }
      {
        assertion =
          cfg.modelWorkerSettings.MODEL_WORKER_LEASE_SECONDS
          > 2 * cfg.modelWorkerSettings.MODEL_WORKER_HEARTBEAT_SECONDS;
        message = "naming model lease must exceed two heartbeat intervals.";
      }
      {
        assertion =
          cfg.revalidationWorkerSettings.REGISTRY_REVALIDATION_WORKER_TIMEOUT_SECONDS
          > cfg.revalidationWorkerSettings.REGISTRY_REVALIDATION_WORKER_LEASE_SECONDS;
        message = "naming revalidation timeout must exceed its renewable lease.";
      }
      {
        assertion = cfg.allowedHosts != [ ] && cfg.allowedOrigins != [ ];
        message = "naming requires explicit private HTTP hosts and origins.";
      }
    ];
    nixk3s.apps = {
      naming = {
        namespace = cfg.namespace;
        createNamespace = true;
        origin = "nixapps";
        identity = "naming-web";
        slot = cfg.webSlot;
        image = cfg.webImage;
        exposure = "nb";
        ports.http = {
          number = 8080;
          servicePort = 80;
        };
        probes.readiness = {
          port = "http";
          path = "/healthz";
        };
        probes.liveness = {
          port = "http";
          path = "/healthz";
          periodSeconds = 30;
        };
        inherit security;
        state.runtime = runtime;
      };
      naming-api = {
        namespace = cfg.namespace;
        origin = "nixapps";
        identity = "naming-runtime";
        slot = cfg.apiSlot;
        image = cfg.workerImage;
        command = [ "/usr/local/bin/namer-api" ];
        init = [ (migration "naming-api") ];
        exposure = "internal";
        ports.http.number = 8000;
        env =
          timedDatabaseEnv
          // commonEnv
          // admissionEnv
          // catalogueEnv
          // accountEnv
          // env cfg.apiSettings
          // {
            NAMING_HTTP_BIND = "0.0.0.0:8000";
            NAMING_HTTP_ALLOWED_HOSTS = lib.concatStringsSep "," cfg.allowedHosts;
            NAMING_HTTP_ALLOWED_ORIGINS = lib.concatStringsSep "," cfg.allowedOrigins;
          };
        secrets = accountSecret "naming-api" // {
          database = databaseSecret "naming-api";
          cursor = {
            secret = cfg.cursorSecretName;
            env.NAMING_CURSOR_SIGNING_SECRET = cfg.cursorSecretKey;
          };
        };
        probes.readiness = {
          port = "http";
          path = "/readyz";
        };
        probes.liveness = {
          port = "http";
          path = "/livez";
          periodSeconds = 30;
        };
        inherit security;
        state.runtime = runtime;
      };
      naming-worker = lib.recursiveUpdate (worker "naming-worker" "namer-contract-worker") {
        env =
          databaseEnv
          // admissionEnv
          // env cfg.contractWorkerSettings
          // {
            NAMING_WORK_QUEUE_CAPACITY = toString cfg.queueSettings.WORK_QUEUE_CAPACITY;
            NAMING_WORKER_MAX_ACTIVE_TOTAL = "1"; # v1 provider admission is process-local.
            NAMING_SNAPSHOT_ROOT = "/var/lib/naming/indexes";
          };
        secrets = {
          database = databaseSecret "naming-worker";
        }
        // registrySecrets;
        state.indexes = {
          claim = cfg.snapshotClaimName;
          mountPath = "/var/lib/naming/indexes";
          readOnly = true;
        };
      };
      naming-model-worker = lib.recursiveUpdate (worker "naming-model-worker" "namer-model-worker") {
        env = timedDatabaseEnv // commonEnv // catalogueEnv // accountEnv // env cfg.modelWorkerSettings;
        secrets = {
          database = databaseSecret "naming-model-worker";
        }
        // cfg.modelSecrets
        // accountSecret "naming-model-worker";
        init = [
          (migration "naming-model-worker")
        ]
        ++ lib.optional accountsEnabled {
          name = "prepare-native-homes";
          image = cfg.workerImage;
          command = [
            "/usr/bin/install"
            "-d"
            "-m"
            "0700"
            "/state/native-accounts/chatgpt"
            "/state/native-accounts/opencode-go"
          ];
          security = builtins.removeAttrs security [
            "runAsNonRoot"
            "seccomp"
          ];
          resources = config.nixk3s.apps.naming-model-worker.resources;
          mounts.agent-homes = [ { mountPath = "/state"; } ];
        };
        state = lib.optionalAttrs accountsEnabled {
          agent-homes = {
            claim = cfg.agentStateClaimName;
            mounts = [
              {
                mountPath = "/var/lib/naming/agents";
                subPath = "native-accounts";
              }
            ];
          };
        };
      };
      naming-indexer = lib.recursiveUpdate (worker "naming-indexer" "namer-snapshot-worker") {
        env =
          databaseEnv
          // env cfg.snapshotWorkerSettings
          // {
            NAMING_SNAPSHOT_ROOT = "/var/lib/naming/indexes";
            NAMING_FEEDCTL = "/usr/local/bin/feedctl";
            NAMING_SNAPSHOTCTL = "/usr/local/bin/snapshotctl";
            NAMING_SNAPSHOT_WORKER_ONCE = "false";
            TMPDIR = "/tmp";
          };
        secrets = {
          database = databaseSecret "naming-indexer";
        }
        // registrySecrets;
        state.indexes = {
          claim = cfg.snapshotClaimName;
          mountPath = "/var/lib/naming/indexes";
        };
      };
      naming-verifier =
        lib.recursiveUpdate (worker "naming-verifier" "namer-registry-revalidation-worker")
          {
            env =
              databaseEnv
              // env cfg.revalidationWorkerSettings
              // {
                NAMING_REGISTRY_REVALIDATION_WORKER_ONCE = "false";
              };
            secrets = {
              database = databaseSecret "naming-verifier";
            }
            // registrySecrets;
          };
    };
  };
}
