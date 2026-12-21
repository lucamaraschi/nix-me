use std::collections::BTreeSet;

use anyhow::{anyhow, bail, Result};
use serde::Deserialize;
use serde_json::{json, Value};

use crate::capture::redact_secrets;
use crate::model::{validate_value_type, ConfigEntry, Confirm, Host, KeySchema, Recipe, ValueType};
use crate::prefs::PrefStore;

struct Preference<'a> {
    domain: &'a str,
    key: &'a str,
    schema: &'a KeySchema,
    path: Vec<String>,
}

fn eligible_preferences(recipe: &Recipe) -> impl Iterator<Item = Preference<'_>> {
    let defaults_count = recipe
        .config
        .iter()
        .filter(|e| matches!(e, ConfigEntry::Defaults(_)))
        .count();
    recipe
        .config
        .iter()
        .filter_map(move |entry| match entry {
            ConfigEntry::Defaults(entry)
                if !recipe.sandboxed
                    && entry.domain == recipe.bundle_id
                    && entry.confirm == Confirm::None =>
            {
                Some(entry)
            }
            _ => None,
        })
        .flat_map(move |entry| {
            entry.keys.iter().filter_map(move |(key, schema)| {
                if !matches!(
                    schema.value_type,
                    ValueType::Bool | ValueType::Int | ValueType::Float | ValueType::String
                ) {
                    return None;
                }
                let mut path = Vec::new();
                if entry.binds.is_some() || defaults_count > 1 {
                    path.push(entry.binds.clone().unwrap_or_else(|| "defaults".into()));
                }
                path.push(key.clone());
                Some(Preference {
                    domain: &entry.domain,
                    key,
                    schema,
                    path,
                })
            })
        })
}

fn value_at<'a>(value: &'a Value, path: &[String]) -> Option<&'a Value> {
    path.iter().try_fold(value, |value, key| value.get(key))
}

fn safe(preference: &Preference<'_>, value: &Value) -> bool {
    if !validate_value_type(value, preference.schema.value_type) {
        return false;
    }
    let mut object = preference
        .path
        .iter()
        .rev()
        .fold(value.clone(), |value, key| json!({(key): value}));
    redact_secrets(&mut object, &BTreeSet::new()).is_empty()
}

fn matches(preference: &Preference<'_>, left: &Value, right: &Value) -> bool {
    if preference.schema.value_type == ValueType::Float {
        return left
            .as_f64()
            .zip(right.as_f64())
            .is_some_and(|(a, b)| a == b);
    }
    left == right
}

fn same(preference: &Preference<'_>, left: Option<&Value>, right: Option<&Value>) -> bool {
    match (left, right) {
        (Some(left), Some(right)) => matches(preference, left, right),
        (None, None) => true,
        _ => false,
    }
}

/// Advertise only the saved scalar values the same recipe and redaction policy can restore.
pub fn review<P: PrefStore>(
    recipe: &Recipe,
    current: &Value,
    saved: &Value,
    prefs: &P,
) -> Vec<Value> {
    eligible_preferences(recipe).filter_map(|preference| {
        let expected = value_at(saved, &preference.path)?;
        if !safe(&preference, expected) {
            return None;
        }
        let actual = prefs.read(preference.domain, preference.key, preference.schema.host).ok()?;
        let captured = value_at(current, &preference.path);
            if !same(&preference, actual.as_ref(), captured) {
            return None;
        }
        let can_restore = !prefs.is_forced(preference.domain, preference.key).unwrap_or(true)
            && actual.as_ref().is_none_or(|actual| safe(&preference, actual) && !matches(&preference, actual, expected));
        Some(json!({
            "path": preference.path, "savedValue": expected, "canRestore": can_restore,
            "domain": preference.domain, "host": preference.schema.host, "type": preference.schema.value_type,
            "matching": actual.as_ref().is_some_and(|a| matches(&preference, a, expected))
        }))
    }).collect()
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct RestoreProperty {
    path: Vec<String>,
    domain: String,
    host: Host,
    #[serde(rename = "type")]
    value_type: ValueType,
    current_value: Value,
    saved_value: Value,
}

/// Preflight the complete selection, then write and verify only those keys.
pub fn restore<P: PrefStore>(
    recipe: &Recipe,
    changes: &[RestoreProperty],
    prefs: &mut P,
    dry_run: bool,
) -> Result<()> {
    if changes.is_empty() || changes.len() > 100 {
        bail!("Select between one and 100 preferences to restore");
    }
    let mut keys = BTreeSet::new();
    let mut prepared = Vec::new();
    for change in changes {
        let preference = eligible_preferences(recipe)
            .find(|preference| preference.path == change.path)
            .ok_or_else(|| anyhow!("A selected property is not supported for restore"))?;
        if !keys.insert((preference.domain, preference.key, preference.schema.host))
            || preference.domain != change.domain
            || preference.schema.host != change.host
            || preference.schema.value_type != change.value_type
            || !safe(&preference, &change.saved_value)
            || (!change.current_value.is_null() && !safe(&preference, &change.current_value))
            || prefs.is_forced(preference.domain, preference.key)?
        {
            bail!("A selected preference is restricted, invalid, or duplicated");
        }
        let prior = prefs.read(preference.domain, preference.key, preference.schema.host)?;
        if !same(
            &preference,
            prior.as_ref(),
            (!change.current_value.is_null()).then_some(&change.current_value),
        ) {
            bail!("This Mac's preferences changed since review; check again");
        }
        prepared.push((preference, prior, &change.saved_value));
    }
    if dry_run {
        return Ok(());
    }

    let mut attempted = 0;
    let apply = (|| -> Result<()> {
        for (preference, previous, desired) in &prepared {
            let (domain, key, host) = (preference.domain, preference.key, preference.schema.host);
            if prefs.is_forced(domain, key)? || prefs.read(domain, key, host)? != *previous {
                bail!("A selected preference changed during restore");
            }
            attempted += 1;
            prefs.write_typed(domain, key, desired, host, preference.schema.value_type)?;
            prefs.synchronize(domain)?;
            if !prefs
                .read(domain, key, host)?
                .as_ref()
                .is_some_and(|value| matches(preference, value, desired))
            {
                bail!("Could not verify a restored preference");
            }
        }
        Ok(())
    })();
    if let Err(error) = apply {
        let mut rollback_failed = false;
        for (preference, previous, desired) in prepared[..attempted].iter().rev() {
            let (domain, key, host) = (preference.domain, preference.key, preference.schema.host);
            let rolled_back = (|| -> Result<()> {
                let current = prefs.read(domain, key, host)?;
                if same(preference, current.as_ref(), previous.as_ref()) {
                    return Ok(());
                }
                if prefs.is_forced(domain, key)?
                    || !current
                        .as_ref()
                        .is_some_and(|value| matches(preference, value, desired))
                {
                    bail!("Preference changed outside Nix Me");
                }
                if let Some(previous) = previous {
                    prefs.write_typed(domain, key, previous, host, preference.schema.value_type)?;
                } else {
                    prefs.delete(domain, key, host)?;
                }
                prefs.synchronize(domain)?;
                if !same(
                    preference,
                    prefs.read(domain, key, host)?.as_ref(),
                    previous.as_ref(),
                ) {
                    bail!("Could not verify preference rollback");
                }
                Ok(())
            })();
            rollback_failed |= rolled_back.is_err();
        }
        if rollback_failed {
            bail!(
                "Restore failed and rollback could not be verified; check these preferences again"
            );
        }
        return Err(error);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::prefs::FakePrefStore;

    fn fixture() -> Recipe {
        serde_yaml::from_str(
            r#"
schema_version: 1
id: test
name: Test
bundle_id: com.example.Test
config:
  - kind: defaults
    domain: com.example.Test
    keys:
      size: {type: float}
      enabled: {type: bool}
      forced: {type: bool}
      apiToken: {type: string}
      complex: {type: array}
"#,
        )
        .unwrap()
    }

    #[test]
    fn review_covers_safe_differences_and_missing_keys_only() {
        let recipe = fixture();
        let mut prefs = FakePrefStore::default();
        prefs.set(&recipe.bundle_id, "size", Host::Any, json!(12.0));
        prefs
            .forced
            .insert((recipe.bundle_id.clone(), "forced".into()), true);
        let rows = review(
            &recipe,
            &json!({"size": 12}),
            &json!({
                "size": 5, "enabled": true, "forced": false, "apiToken": "secret", "complex": [1]
            }),
            &prefs,
        );
        assert_eq!(
            rows.iter()
                .map(|row| (&row["path"][0], &row["canRestore"]))
                .collect::<Vec<_>>(),
            vec![
                (&json!("enabled"), &json!(true)),
                (&json!("forced"), &json!(false)),
                (&json!("size"), &json!(true))
            ]
        );
        assert!(review(&recipe, &json!({}), &json!({"size": 5}), &prefs).is_empty());
    }

    #[test]
    fn restore_preflights_the_whole_selection_and_touches_only_reviewed_keys() {
        let recipe = fixture();
        let mut prefs = FakePrefStore::default();
        prefs.set(&recipe.bundle_id, "size", Host::Any, json!(12.0));
        prefs.set(&recipe.bundle_id, "unrelated", Host::Any, json!(true));
        let mut changes: Vec<RestoreProperty> = serde_json::from_value(json!([
            {"path":["size"],"domain":"com.example.Test","host":"any","type":"float","currentValue":12,"savedValue":5},
            {"path":["enabled"],"domain":"com.example.Test","host":"any","type":"bool","currentValue":false,"savedValue":true}
        ])).unwrap();
        assert!(restore(&recipe, &changes, &mut prefs, false).is_err());
        assert_eq!(
            prefs.read(&recipe.bundle_id, "size", Host::Any).unwrap(),
            Some(json!(12.0))
        );
        changes[1].current_value = Value::Null;
        restore(&recipe, &changes, &mut prefs, true).unwrap();
        assert_eq!(
            prefs.read(&recipe.bundle_id, "enabled", Host::Any).unwrap(),
            None
        );
        restore(&recipe, &changes, &mut prefs, false).unwrap();
        assert_eq!(
            prefs.read(&recipe.bundle_id, "enabled", Host::Any).unwrap(),
            Some(json!(true))
        );
        assert_eq!(
            prefs
                .read(&recipe.bundle_id, "unrelated", Host::Any)
                .unwrap(),
            Some(json!(true))
        );
    }

    #[test]
    fn restore_rolls_back_a_previous_write_if_the_next_write_fails() {
        struct FailingStore(FakePrefStore);
        impl PrefStore for FailingStore {
            fn read(&self, domain: &str, key: &str, host: Host) -> Result<Option<Value>> {
                self.0.read(domain, key, host)
            }
            fn write(&mut self, domain: &str, key: &str, value: &Value, host: Host) -> Result<()> {
                if key == "size" {
                    bail!("test write failure");
                }
                self.0.write(domain, key, value, host)
            }
            fn delete(&mut self, domain: &str, key: &str, host: Host) -> Result<()> {
                self.0.delete(domain, key, host)
            }
            fn is_forced(&self, domain: &str, key: &str) -> Result<bool> {
                self.0.is_forced(domain, key)
            }
            fn list_keys(&self, domain: &str, host: Host) -> Result<Vec<String>> {
                self.0.list_keys(domain, host)
            }
            fn synchronize(&mut self, domain: &str) -> Result<()> {
                self.0.synchronize(domain)
            }
        }
        let recipe = fixture();
        let mut prefs = FailingStore(FakePrefStore::default());
        let changes: Vec<RestoreProperty> = serde_json::from_value(json!([
            {"path":["enabled"],"domain":"com.example.Test","host":"any","type":"bool","currentValue":null,"savedValue":true},
            {"path":["size"],"domain":"com.example.Test","host":"any","type":"float","currentValue":null,"savedValue":5}
        ])).unwrap();
        assert_eq!(
            restore(&recipe, &changes, &mut prefs, false)
                .unwrap_err()
                .to_string(),
            "test write failure"
        );
        assert!(prefs.0.values.is_empty());
        assert_eq!(prefs.0.synchronized.len(), 2);
    }
}
