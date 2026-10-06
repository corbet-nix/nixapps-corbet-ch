# SPDX-License-Identifier: MIT OR Apache-2.0
{
  nixidy.target.repository = "https://example.com/example-org/example-gitops.git";
  nixidy.target.branch = "main";

  nixk3s.tenancy.projects.apps.destinationNamespaces = [ "example-naming" ];
  nixk3s.appPlatform.hostPathNodeSelector."kubernetes.io/hostname" = "example-node";
  nixk3s.appPlatform.identities = {
    naming-web = {
      uid = 101;
      gid = 101;
      fsGroup = 101;
    };
    naming-runtime = {
      uid = 10001;
      gid = 10001;
      fsGroup = 10001;
    };
  };
  nixk3s.addressing = {
    enable = true;
    bands.apps = {
      base = 160;
      size = 16;
      description = "ordinary applications";
    };
    bindings.nixapps = "apps";
  };

  nixapps.apps.naming = {
    enable = true;
    namespace = "example-naming";
    webImage = "registry.example.com/naming-web:1@sha256:0000000000000000000000000000000000000000000000000000000000000000";
    workerImage = "registry.example.com/naming-worker:1@sha256:2222222222222222222222222222222222222222222222222222222222222222";
    snapshotClaimName = "example-naming-indexes";
    databaseHost = "postgres.database.svc.cluster.local";
    databaseSecretName = "example-naming-database";
    webSlot = 161;
    apiSlot = 162;
    cursorSecretName = "example-naming-cursors";
    accountQueueSecretName = "example-naming-accounts";
    agentStateClaimName = "example-naming-indexes";
    agentAccounts = [
      {
        id = "chatgpt";
        label = "ChatGPT";
        kind = "chatgpt";
        program = "/opt/namer/bin/codex";
        home = "/var/lib/naming/agents/chatgpt";
      }
      {
        id = "opencode-go";
        label = "OpenCode Go";
        kind = "opencode_go";
        program = "/opt/namer/bin/opencode";
        home = "/var/lib/naming/agents/opencode-go";
      }
    ];
    allowedHosts = [ "naming.internal" ];
    allowedOrigins = [ "https://naming.internal" ];
    modelCatalogue = {
      schema_version = 1;
      models = [
        {
          id = "local";
          provider_id = "local";
          adapter_kind = "openai_compatible";
          model_name = "example-chat-model";
          endpoint = "http://llm.example-naming.svc.cluster.local:4000/v1";
          credential_env = "NAMING_LOCAL_MODEL_KEY";
          capabilities.structured_output = true;
          max_concurrency = 1;
          allowed_phases = [
            "ordinary_chat"
            "contract_compile"
            "calibration_semantic"
            "semantic_gate"
            "semantic_ranking"
            "supervisor_training"
            "supervisor_hidden_validation"
            "final_advice"
          ];
          default_phases = [
            "ordinary_chat"
            "contract_compile"
            "calibration_semantic"
            "semantic_gate"
            "semantic_ranking"
            "supervisor_training"
            "supervisor_hidden_validation"
            "final_advice"
          ];
        }
      ];
    };
    modelSecrets.local = {
      secret = "example-naming-llm";
      env.NAMING_LOCAL_MODEL_KEY = "api-key";
    };
    modelPhasePolicy = {
      schema_version = 1;
      phases = {
        ordinary_chat = {
          deadline_milliseconds = 180000;
          synchronous_wait_milliseconds = 5000;
          max_output_tokens = 8192;
        };
        contract_compile = {
          deadline_milliseconds = 180000;
          synchronous_wait_milliseconds = 5000;
          max_output_tokens = 8192;
        };
        calibration_semantic = {
          deadline_milliseconds = 180000;
          synchronous_wait_milliseconds = 5000;
          max_output_tokens = 8192;
        };
        semantic_gate = {
          deadline_milliseconds = 180000;
          synchronous_wait_milliseconds = 5000;
          max_output_tokens = 8192;
        };
        semantic_ranking = {
          deadline_milliseconds = 180000;
          synchronous_wait_milliseconds = 5000;
          max_output_tokens = 8192;
        };
        supervisor_training = {
          deadline_milliseconds = 180000;
          synchronous_wait_milliseconds = 5000;
          max_output_tokens = 8192;
        };
        supervisor_hidden_validation = {
          deadline_milliseconds = 180000;
          synchronous_wait_milliseconds = 5000;
          max_output_tokens = 8192;
        };
        final_advice = {
          deadline_milliseconds = 180000;
          synchronous_wait_milliseconds = 5000;
          max_output_tokens = 8192;
        };
      };
    };
    databaseSettings = {
      DB_STATEMENT_TIMEOUT_MS = 30000;
      DB_LOCK_TIMEOUT_MS = 5000;
      DB_IDLE_TIMEOUT_MS = 30000;
    };
    queueSettings = {
      MODEL_QUEUE_CAPACITY = 100;
      WORK_QUEUE_CAPACITY = 1000;
      PARTITION_EXECUTION_TIMEOUT_SECONDS = 300;
    };
    admissionSettings = {
      WORKER_MAX_CALIBRATION_PROBES = 10000;
      WORKER_MAX_EXACT_CARDINALITY = 1000000000;
      WORKER_MAX_PARTITIONS = 1000;
      WORKER_MAX_PARTITION_CANDIDATES = 100000;
      WORKER_MAX_RULE_EVALUATIONS_PER_PARTITION = 1000000;
      WORKER_MAX_REGISTRY_CHECKS_PER_PARTITION = 1600000;
      WORKER_MAX_REGISTRY_TARGETS = 16;
    };
    apiSettings = {
      DATABASE_POOL_SIZE = 8;
      CONTROL_HEARTBEAT_SECONDS = 10;
      HEARTBEAT_STALE_SECONDS = 30;
      FINAL_VERIFICATION_EXECUTION_TIMEOUT_SECONDS = 300;
      CHAT_CONTEXT_MESSAGES = 40;
      CHAT_CONTEXT_BYTES = 200000;
      MAX_SYNCHRONOUS_MODEL_WAITERS = 32;
    };
    modelWorkerSettings = {
      MODEL_WORKER_POOL_SIZE = 8;
      SEMANTIC_BATCH_CANDIDATES = 100;
      SEMANTIC_BATCH_PAIRS = 512;
      RANKING_EXECUTION_TIMEOUT_SECONDS = 300;
      MODEL_WORKER_HEARTBEAT_SECONDS = 10;
      MODEL_WORKER_POLL_MILLISECONDS = 100;
      MODEL_WORKER_LEASE_SECONDS = 60;
      MODEL_WORKER_RETRY_DELAY_SECONDS = 2;
      MODEL_WORKER_PRIORITY_AGING_SECONDS = 30;
      MODEL_WORKER_INTERACTIVE_BURST = 8;
      MODEL_WORKER_MAX_ACTIVE_TOTAL = 4;
      MODEL_WORKER_MAX_ATTEMPTS = 3;
    };
    contractWorkerSettings = {
      WORKER_POLL_SECONDS = 1;
      WORKER_LEASE_SECONDS = 60;
      WORKER_MAX_ATTEMPTS = 3;
      WORKER_MAX_PARTITION_WORKING_SET_BYTES = 536870912;
    };
    snapshotWorkerSettings = {
      SNAPSHOT_WORKER_POLL_SECONDS = 10;
      SNAPSHOT_WORKER_LEASE_SECONDS = 300;
      SNAPSHOT_WORKER_MAX_ATTEMPTS = 3;
      SNAPSHOT_WORKER_TIMEOUT_SECONDS = 900;
    };
    revalidationWorkerSettings = {
      REGISTRY_REVALIDATION_WORKER_POLL_SECONDS = 10;
      REGISTRY_REVALIDATION_WORKER_LEASE_SECONDS = 300;
      REGISTRY_REVALIDATION_WORKER_MAX_ATTEMPTS = 3;
      REGISTRY_REVALIDATION_WORKER_TIMEOUT_SECONDS = 900;
    };
    migrationSettings = {
      MIGRATION_STATEMENT_TIMEOUT_MS = 300000;
      MIGRATION_LOCK_TIMEOUT_MS = 30000;
    };
  };
}
