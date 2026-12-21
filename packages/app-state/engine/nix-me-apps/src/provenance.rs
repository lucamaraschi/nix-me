use std::collections::BTreeSet;
use std::path::{Path, PathBuf};

use anyhow::{bail, Result};
use serde::Deserialize;
use serde_json::{json, Value};

use crate::capture::redact_secrets;
use crate::model::{
    deep_merge, load_values, validate_value_type, ConfigEntry, FileFormat, Recipe, ValueType,
};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Inputs {
    enabled: bool,
    value_files: Vec<PathBuf>,
    value_sources: Option<Vec<Source>>,
    value_source_root: Option<PathBuf>,
}

#[derive(Deserialize)]
struct Source {
    path: PathBuf,
    scope: String,
    profile: Option<String>,
}

type PropertyPath = Vec<String>;

struct Property {
    display: PropertyPath,
    // For defaults, the explicit bind overrides root shorthand after the file merge.
    candidates: Vec<PropertyPath>,
}

pub fn resolve(recipe: &Recipe, inputs: Inputs, checkout: &Path) -> Result<Value> {
    let mut merged = Value::Null;
    let mut files = Vec::new();
    for file in &inputs.value_files {
        let mut values = load_values(std::slice::from_ref(file))?;
        let app = values.remove(&recipe.id);
        if let Some(value) = &app {
            deep_merge(&mut merged, value);
        }
        files.push(app.unwrap_or(Value::Null));
    }
    if !merged.is_object() && !merged.is_null() {
        bail!("The configured application settings must be an object");
    }
    let metadata = inputs.value_sources.as_ref().filter(|sources| {
        sources.len() == inputs.value_files.len()
            && sources
                .iter()
                .zip(&inputs.value_files)
                .all(|(s, f)| s.path == *f)
    });
    let file_sources = inputs
        .value_files
        .iter()
        .enumerate()
        .map(|(i, path)| {
            describe_source(
                path,
                metadata.map(|sources| &sources[i]),
                inputs.value_source_root.as_deref(),
                checkout,
            )
        })
        .collect::<Vec<_>>();

    let properties = recipe_properties(recipe, &merged)
        .into_iter()
        .filter_map(|property| {
            let key = property
                .candidates
                .iter()
                .find(|p| at(&merged, p).is_some())?;
            let winner = files.iter().rposition(|app| at(app, key).is_some())?;
            let value = at(&merged, key)?;
            let visible = safe(&property.display, value) && safe(key, value);
            let inherited = files
                .iter()
                .enumerate()
                .rev()
                .flat_map(|(i, app)| {
                    property.candidates.iter().filter_map({
                        let display = &property.display;
                        let source = &file_sources[i];
                        move |candidate| {
                            let value = at(app, candidate)?;
                            (i != winner || candidate != key).then_some(())?;
                            (safe(display, value) && safe(candidate, value))
                                .then(|| contribution(value, source))
                        }
                    })
                })
                .collect::<Vec<_>>();
            Some(json!({
                "path": pointer(&property.display),
                "effective": if visible { contribution(value, &file_sources[winner]) }
                    else { json!({"value":null,"source":file_sources[winner]}) },
                "inherited": if visible { inherited } else { vec![] }
            }))
        })
        .collect::<Vec<_>>();
    Ok(json!({"schemaVersion":1, "enabled":inputs.enabled, "properties":properties}))
}

fn contribution(value: &Value, source: &Value) -> Value {
    json!({"value": value.to_string(), "source": source})
}

fn at<'a>(value: &'a Value, path: &[String]) -> Option<&'a Value> {
    path.iter().try_fold(value, |value, key| value.get(key))
}

fn pointer(path: &[String]) -> String {
    format!(
        "/{}",
        path.iter()
            .map(|key| key.replace('~', "~0").replace('/', "~1"))
            .collect::<Vec<_>>()
            .join("/")
    )
}

fn safe(path: &[String], value: &Value) -> bool {
    let mut wrapped = path
        .iter()
        .rev()
        .fold(value.clone(), |value, key| json!({(key): value}));
    redact_secrets(&mut wrapped, &BTreeSet::new()).is_empty()
}

fn recipe_properties(recipe: &Recipe, merged: &Value) -> Vec<Property> {
    let defaults_count = recipe
        .config
        .iter()
        .filter(|e| matches!(e, ConfigEntry::Defaults(_)))
        .count();
    let named = recipe
        .config
        .iter()
        .filter_map(ConfigEntry::bind)
        .collect::<BTreeSet<_>>();
    let mut properties = Vec::new();
    for entry in &recipe.config {
        match entry {
            ConfigEntry::Defaults(entry) => {
                let bind = entry.binds.as_deref().unwrap_or("defaults");
                for (key, schema) in &entry.keys {
                    if schema.value_type == ValueType::Data {
                        continue;
                    }
                    let explicit = vec![bind.to_owned(), key.clone()];
                    let mut candidates = vec![explicit.clone()];
                    if defaults_count == 1 && !named.contains(key) {
                        candidates.push(vec![key.clone()]);
                    }
                    if let Some((active, value)) = candidates
                        .iter()
                        .find_map(|path| at(merged, path).map(|value| (path, value)))
                    {
                        if !validate_value_type(value, schema.value_type) {
                            continue;
                        }
                        let display = if defaults_count == 1 && entry.binds.is_none() {
                            vec![key.clone()]
                        } else {
                            explicit
                        };
                        collect_leaves(value, &mut Vec::new(), &mut |suffix| {
                            // Once a defaults bind is chosen, shorthand cannot fill gaps
                            // in its object. It can only explain overridden matching leaves.
                            let mut paths = vec![active
                                .iter()
                                .cloned()
                                .chain(suffix.iter().cloned())
                                .collect()];
                            paths.extend(candidates.iter().filter(|path| *path != active).map(
                                |path| path.iter().cloned().chain(suffix.iter().cloned()).collect(),
                            ));
                            properties.push(Property {
                                display: display
                                    .iter()
                                    .cloned()
                                    .chain(suffix.iter().cloned())
                                    .collect(),
                                candidates: paths,
                            });
                        });
                    }
                }
            }
            ConfigEntry::File(entry) if entry.format != FileFormat::Text => {
                if let Some(policy) = &entry.paths {
                    let root = vec![entry.binds.clone().unwrap_or_else(|| "file".into())];
                    if let Some(value) = at(merged, &root) {
                        append_file_properties(
                            value,
                            &root,
                            &policy.allow,
                            &policy.sensitive,
                            &mut properties,
                        );
                    }
                }
            }
            ConfigEntry::Command(entry) => {
                let path = vec![entry.name.clone()];
                if at(merged, &path).is_some_and(Value::is_array) {
                    properties.push(Property {
                        display: path.clone(),
                        candidates: vec![path],
                    });
                }
            }
            ConfigEntry::CommandValue(entry) => {
                let path = vec![entry.name.clone()];
                if at(merged, &path)
                    .is_some_and(|value| validate_value_type(value, entry.value_type))
                {
                    properties.push(Property {
                        display: path.clone(),
                        candidates: vec![path],
                    });
                }
            }
            _ => {}
        }
    }
    properties.sort_by(|a, b| a.display.cmp(&b.display));
    properties
}

fn append_file_properties(
    value: &Value,
    root: &[String],
    allowed: &[String],
    sensitive: &[String],
    properties: &mut Vec<Property>,
) {
    fn within(path: &str, parent: &str) -> bool {
        path == parent
            || path
                .strip_prefix(parent)
                .is_some_and(|tail| tail.starts_with('/'))
    }
    collect_leaves(value, &mut Vec::new(), &mut |suffix| {
        let relative = pointer(suffix);
        if !suffix.is_empty()
            && allowed.iter().any(|allowed| within(&relative, allowed))
            && !sensitive
                .iter()
                .any(|s| within(&relative, s) || within(s, &relative))
        {
            let path: PropertyPath = root.iter().cloned().chain(suffix.iter().cloned()).collect();
            properties.push(Property {
                display: path.clone(),
                candidates: vec![path],
            });
        }
    });
}

fn collect_leaves(value: &Value, path: &mut PropertyPath, visit: &mut impl FnMut(&[String])) {
    if let Some(object) = value.as_object().filter(|object| !object.is_empty()) {
        for (key, child) in object {
            path.push(key.clone());
            collect_leaves(child, path, visit);
            path.pop();
        }
    } else {
        visit(path);
    }
}

fn describe_source(
    file: &Path,
    source: Option<&Source>,
    root: Option<&Path>,
    checkout: &Path,
) -> Value {
    let relative = root
        .and_then(|root| file.strip_prefix(root).ok())
        .or_else(|| file.strip_prefix(checkout).ok());
    let shown = relative.unwrap_or(file).to_string_lossy();
    let inferred = shown
        .strip_prefix("config/app-state/profiles/")
        .and_then(|rest| rest.split_once('/'));
    let scope = source
        .map(|source| source.scope.as_str())
        .unwrap_or_else(|| {
            if inferred.is_some() {
                "profile"
            } else if shown.starts_with("config/app-state/shared/") {
                "shared"
            } else if shown.starts_with("config/app-state/machines/") {
                "machine"
            } else {
                "base"
            }
        });
    let profile = source
        .and_then(|source| source.profile.as_deref())
        .or_else(|| inferred.map(|(profile, _)| profile));
    let label = match (scope, profile) {
        ("shared", _) => "All machines".into(),
        ("profile", Some(profile)) => format!("Profile: {profile}"),
        ("machine", _) => "This machine".into(),
        _ if shown.starts_with("packages/app-state/values/") => "Built-in defaults".into(),
        _ => "Additional values".into(),
    };
    json!({"path": shown, "label": label, "scope": scope, "profile": profile})
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    fn resolve_fixture(recipe: &Recipe, layers: &[(&str, &str, Option<&str>, &str)]) -> Value {
        let root = TempDir::new().unwrap();
        let mut sources = Vec::new();
        for (relative, scope, profile, data) in layers {
            let path = root.path().join(relative);
            std::fs::create_dir_all(path.parent().unwrap()).unwrap();
            std::fs::write(&path, data).unwrap();
            sources.push(Source {
                path,
                scope: (*scope).into(),
                profile: profile.map(str::to_owned),
            });
        }
        let inputs = Inputs {
            enabled: true,
            value_files: sources.iter().map(|source| source.path.clone()).collect(),
            value_sources: Some(sources),
            value_source_root: Some(root.path().to_owned()),
        };
        resolve(recipe, inputs, Path::new("/not/the/source/root")).unwrap()
    }

    fn property<'a>(report: &'a Value, path: &str) -> &'a Value {
        report["properties"]
            .as_array()
            .unwrap()
            .iter()
            .find(|row| row["path"] == path)
            .unwrap()
    }

    #[test]
    fn reports_each_winning_leaf_and_overridden_layers() {
        let recipe = serde_yaml::from_str(
            r#"
schema_version: 1
id: example
name: Example
bundle_id: com.example.App
config:
  - kind: defaults
    domain: com.example.App
    keys:
      size: {type: int}
      layout: {type: dict}
      apiToken: {type: string}
  - kind: file
    path: ~/example.json
    format: json
    merge: deep_merge
    binds: prefs
    paths: {allow: [/layout], sensitive: [/private]}
  - kind: file
    path: ~/example.txt
    format: text
    merge: replace
    binds: notes
    export: reviewed_text
"#,
        )
        .unwrap();
        let report = resolve_fixture(&recipe, &[
            ("packages/app-state/values/example.yaml", "base", None,
             "example: {size: 1, layout: {gap: 4, padding: 2}, prefs: {layout: {gap: 4, padding: 2}}, notes: no-preview}"),
            ("custom/shared/settings.json", "shared", None,
             r#"{"example":{"size":2,"layout":{"gap":8},"prefs":{"layout":{"gap":8},"private":"hidden-value"}}}"#),
            ("custom/profiles/work/extra.yaml", "profile", Some("work"),
             "example: {size: 3, layout: {padding: 6}, prefs: {layout: {padding: 6}}, apiToken: do-not-show}"),
            ("custom/machines/mac/settings.json", "machine", None,
             r#"{"example":{"size":4}}"#),
        ]);
        let size = property(&report, "/size");
        assert_eq!(size["effective"]["source"]["scope"], "machine");
        assert_eq!(size["effective"]["value"], "4");
        assert_eq!(size["inherited"][0]["source"]["profile"], "work");
        assert_eq!(size["inherited"][1]["source"]["scope"], "shared");
        assert_eq!(size["inherited"][2]["value"], "1");
        for path in ["/layout", "/prefs/layout"] {
            assert_eq!(
                property(&report, &format!("{path}/gap"))["effective"]["source"]["scope"],
                "shared"
            );
            assert_eq!(
                property(&report, &format!("{path}/padding"))["effective"]["source"]["path"],
                "custom/profiles/work/extra.yaml"
            );
        }
        let encoded = report.to_string();
        for private in ["do-not-show", "no-preview", "hidden-value"] {
            assert!(!encoded.contains(private));
        }
    }

    #[test]
    fn explicit_bind_wins_after_file_merge_and_does_not_inherit_shorthand_children() {
        let recipe = serde_yaml::from_str(
            r#"
schema_version: 1
id: example
name: Example
bundle_id: com.example.App
config:
  - kind: defaults
    domain: com.example.App
    keys:
      size: {type: int}
      layout: {type: dict}
"#,
        )
        .unwrap();
        let report = resolve_fixture(
            &recipe,
            &[
                (
                    "base.yaml",
                    "base",
                    None,
                    "example: {defaults: {size: 1, layout: {padding: 4}}}",
                ),
                (
                    "machine.yaml",
                    "machine",
                    None,
                    "example: {size: 9, layout: {extra: 6}}",
                ),
            ],
        );
        assert_eq!(property(&report, "/size")["effective"]["value"], "1");
        assert_eq!(property(&report, "/size")["inherited"][0]["value"], "9");
        assert_eq!(
            property(&report, "/layout/padding")["effective"]["value"],
            "4"
        );
        assert!(!report.to_string().contains("/layout/extra"));
    }
}
