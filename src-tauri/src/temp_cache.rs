//! RayburstCache's IDM-style download cache.
//!
//! The engine stages unfinished downloads in `temp-files-dir` and moves each
//! file to its destination once complete (see `engine/src/disk/File.cc`). The
//! directory is checked before every engine start: an unusable cache is left
//! out of the engine configuration, so downloads still work, written in place,
//! and the frontend reports the problem through [`check_temp_files_dir`].

use std::path::Path;

use crate::error::AppError;

/// System config key shared with the engine option of the same name.
pub(crate) const TEMP_FILES_DIR_KEY: &str = "temp-files-dir";

/// Creates `dir` when missing and proves that a file can be written in it.
pub(crate) fn ensure_writable(dir: &Path) -> Result<(), String> {
    if !dir.is_absolute() {
        return Err(format!(
            "Temporary files directory must be an absolute path: {}",
            dir.display()
        ));
    }
    std::fs::create_dir_all(dir).map_err(|error| {
        format!(
            "Cannot create temporary files directory {}: {error}",
            dir.display()
        )
    })?;
    tempfile::Builder::new()
        .prefix(".rayburstcache-probe-")
        .tempfile_in(dir)
        .map(drop)
        .map_err(|error| {
            format!(
                "Temporary files directory {} is not writable: {error}",
                dir.display()
            )
        })
}

/// The configured cache when it is usable, for the managed engine config.
pub(crate) fn usable_dir(config: &serde_json::Value) -> Option<String> {
    let dir = config
        .get(TEMP_FILES_DIR_KEY)
        .and_then(serde_json::Value::as_str)
        .map(str::trim)
        .filter(|dir| !dir.is_empty())?;
    match ensure_writable(Path::new(dir)) {
        Ok(()) => Some(dir.to_string()),
        Err(error) => {
            log::warn!("temp_cache: staging disabled, downloads are written in place: {error}");
            None
        }
    }
}

/// Checks a temporary files directory before it is saved or used. An empty
/// path is valid: downloads are then written in place.
#[tauri::command]
pub fn check_temp_files_dir(path: String) -> Result<(), AppError> {
    let path = path.trim();
    if path.is_empty() {
        return Ok(());
    }
    ensure_writable(Path::new(path)).map_err(AppError::Io)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_missing_cache_directory_is_created() {
        let root = tempfile::tempdir().expect("tempdir");
        let cache = root.path().join("rayburst").join("inprogress");

        let dir = usable_dir(&json!({ "temp-files-dir": cache.to_str().unwrap() }));

        assert_eq!(dir.as_deref(), cache.to_str());
        assert!(cache.is_dir());
        assert_eq!(
            std::fs::read_dir(&cache).unwrap().count(),
            0,
            "probe removed"
        );
    }

    #[test]
    fn an_empty_or_relative_cache_is_not_used() {
        assert_eq!(usable_dir(&json!({})), None);
        assert_eq!(usable_dir(&json!({ "temp-files-dir": "  " })), None);
        assert_eq!(
            usable_dir(&json!({ "temp-files-dir": "relative/cache" })),
            None
        );
        assert!(check_temp_files_dir(String::new()).is_ok());
        assert!(check_temp_files_dir("relative/cache".into()).is_err());
    }

    #[cfg(unix)]
    #[test]
    fn an_unwritable_cache_is_reported() {
        use std::os::unix::fs::PermissionsExt;
        let root = tempfile::tempdir().expect("tempdir");
        let locked = root.path().join("locked");
        std::fs::create_dir(&locked).unwrap();
        std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o500)).unwrap();
        // Root ignores permission bits; the check is only meaningful otherwise.
        let writable_anyway = tempfile::tempfile_in(&locked).is_ok();

        let result = check_temp_files_dir(locked.to_str().unwrap().into());

        std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o700)).unwrap();
        if !writable_anyway {
            let message = result.expect_err("read-only cache").to_string();
            assert!(message.contains("not writable"), "{message}");
        }
    }
}
