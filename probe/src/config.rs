//! What the probe is told to check, read once from its environment.
//!
//! Every setting is optional: a case whose setting is missing reports `skip`,
//! so one binary serves every deployment and the deployment decides which
//! cases matter (the `check` command's `--require`).

use std::collections::BTreeMap;
use std::path::PathBuf;

#[derive(Clone, Debug, Default)]
pub struct Config {
    /// `PROBE_LISTEN`, default `0.0.0.0:8080`.
    pub listen: String,
    /// `PROBE_SERVICE_NAME`, default `meridian-probe`.
    pub service_name: String,
    /// `PROBE_PLATFORM`: where it runs (`kubernetes`, `docker`, `vm`, ...). Default `unknown`.
    pub platform: String,
    /// `PROBE_INSTANCE`, else `HOSTNAME`, else `/etc/hostname`.
    pub instance: String,
    /// `PROBE_DATABASE_URL`: a PostgreSQL connection string. Never reported.
    pub database_url: Option<String>,
    /// `PROBE_DATABASE_PASSWORD`: the password, when it is kept out of the URL
    /// (a tool that hands a secret over only as a whole variable). Never reported.
    pub database_password: Option<String>,
    /// `PROBE_DEPENDENCIES`: `name=http://host:port/path,...`.
    pub dependencies: Vec<(String, String)>,
    /// `PROBE_DNS_NAMES`: `name,name,...`, each must resolve.
    pub dns_names: Vec<String>,
    /// `PROBE_DATA_DIR`: a directory the service must be able to write.
    pub data_dir: Option<PathBuf>,
    /// `PROBE_EXPECT_ENV_<NAME>=<value>`: the variable `<NAME>` must hold `<value>`.
    pub expect_env: BTreeMap<String, String>,
    /// The environment as it was read, for the config case.
    pub env: BTreeMap<String, String>,
}

impl Config {
    pub fn from_env() -> Config {
        Config::from_vars(std::env::vars())
    }

    pub fn from_vars(vars: impl IntoIterator<Item = (String, String)>) -> Config {
        let env: BTreeMap<String, String> = vars.into_iter().collect();
        let get = |k: &str| env.get(k).filter(|v| !v.is_empty()).cloned();
        let instance = get("PROBE_INSTANCE")
            .or_else(|| get("HOSTNAME"))
            .or_else(|| {
                std::fs::read_to_string("/etc/hostname")
                    .ok()
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
            })
            .unwrap_or_else(|| "unknown".into());
        let dependencies = get("PROBE_DEPENDENCIES")
            .map(|v| {
                v.split(',')
                    .filter(|s| !s.trim().is_empty())
                    .map(|item| match item.split_once('=') {
                        Some((n, u)) => (n.trim().to_string(), u.trim().to_string()),
                        None => (item.trim().to_string(), item.trim().to_string()),
                    })
                    .collect()
            })
            .unwrap_or_default();
        let dns_names = get("PROBE_DNS_NAMES")
            .map(|v| {
                v.split(',')
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
                    .collect()
            })
            .unwrap_or_default();
        let expect_env = env
            .iter()
            .filter_map(|(k, v)| {
                k.strip_prefix("PROBE_EXPECT_ENV_")
                    .map(|name| (name.to_string(), v.clone()))
            })
            .collect();
        Config {
            listen: get("PROBE_LISTEN").unwrap_or_else(|| "0.0.0.0:8080".into()),
            service_name: get("PROBE_SERVICE_NAME").unwrap_or_else(|| "meridian-probe".into()),
            platform: get("PROBE_PLATFORM").unwrap_or_else(|| "unknown".into()),
            instance,
            database_url: get("PROBE_DATABASE_URL"),
            database_password: get("PROBE_DATABASE_PASSWORD"),
            dependencies,
            dns_names,
            data_dir: get("PROBE_DATA_DIR").map(PathBuf::from),
            expect_env,
            env,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vars(pairs: &[(&str, &str)]) -> Config {
        Config::from_vars(pairs.iter().map(|(k, v)| (k.to_string(), v.to_string())))
    }

    #[test]
    fn defaults() {
        let c = vars(&[("HOSTNAME", "pod-1")]);
        assert_eq!(c.listen, "0.0.0.0:8080");
        assert_eq!(c.instance, "pod-1");
        assert!(c.database_url.is_none());
        assert!(c.dependencies.is_empty());
    }

    #[test]
    fn lists_and_expectations() {
        let c = vars(&[
            (
                "PROBE_DEPENDENCIES",
                "api=http://api:8080/v1/report, cache=http://c",
            ),
            ("PROBE_DNS_NAMES", "db, api"),
            ("PROBE_EXPECT_ENV_TIER", "web"),
            ("PROBE_DATABASE_URL", ""),
        ]);
        assert_eq!(
            c.dependencies[0],
            ("api".into(), "http://api:8080/v1/report".into())
        );
        assert_eq!(c.dependencies[1].0, "cache");
        assert_eq!(c.dns_names, vec!["db", "api"]);
        assert_eq!(c.expect_env.get("TIER").map(String::as_str), Some("web"));
        assert!(c.database_url.is_none(), "empty is unset");
    }
}
