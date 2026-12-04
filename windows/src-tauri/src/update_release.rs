use semver::Version;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{fs, io::{self, Read}, path::{Path, PathBuf}};

pub const REPO: &str = "GuLu-Mi/NSVault";

#[derive(Clone)]
pub struct Release {
    pub version: Version,
    pub url: String,
    pub size: u64,
    pub digest: String,
}

pub fn latest_in(releases: &[Value]) -> Option<Release> {
    releases.iter().filter_map(|release| {
        if release["draft"].as_bool()? || release["prerelease"].as_bool()? { return None; }
        let tag = release["tag_name"].as_str()?;
        let version = Version::parse(tag.strip_prefix('v').unwrap_or(tag)).ok()?;
        if !version.pre.is_empty() || !version.build.is_empty() { return None; }
        let filename = format!("NSVault-Windows-{version}-x64-setup.exe");
        let url = format!("https://github.com/{REPO}/releases/download/{tag}/{filename}");
        let asset = release["assets"].as_array()?.iter().find(|asset|
            asset["name"] == filename && asset["browser_download_url"] == url && asset["state"] == "uploaded")?;
        Some(Release {
            version, url, size: asset["size"].as_u64()?,
            digest: asset["digest"].as_str().unwrap_or("").to_owned(),
        })
    }).max_by(|a,b| a.version.cmp(&b.version))
}

pub fn verify(reader: impl Read, release: &Release) -> io::Result<()> {
    let mut reader = reader.take(release.size.saturating_add(1));
    let mut hash = Sha256::new();
    let mut buffer = [0u8; 65536];
    let mut size = 0u64;
    loop {
        let bytes = reader.read(&mut buffer)?;
        if bytes == 0 { break; }
        hash.update(&buffer[..bytes]);
        size += bytes as u64;
    }
    let digest: String = hash.finalize().iter().map(|byte| format!("{byte:02x}")).collect();
    if size == release.size && size > 0 && release.digest == format!("sha256:{digest}") { Ok(()) }
    else { Err(io::Error::new(io::ErrorKind::InvalidData, "Installer digest or size mismatch")) }
}

pub fn clean_installed(cache: &Path, installed: &Version) {
    let Ok(entries) = fs::read_dir(cache.join("updates")) else { return; };
    for entry in entries.flatten() {
        let name = entry.file_name();
        let Some(version) = name.to_str().and_then(|n| n.strip_prefix("NSVault-Windows-"))
            .and_then(|n| n.strip_suffix("-x64-setup.exe")).and_then(|v| Version::parse(v).ok())
        else { continue; };
        if version <= *installed { let _ = fs::remove_file(entry.path()); }
    }
}

pub fn stage_installer(
    release: &Release,
    cache: &Path,
    download: impl FnOnce(&Path) -> Result<(), String>,
) -> Result<PathBuf, String> {
    let work = cache.join("updates");
    let digest = release.digest.strip_prefix("sha256:").unwrap_or("");
    if release.size == 0 || digest.len() != 64 || !digest.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err("Missing installer digest or size".into());
    }
    fs::create_dir_all(&work).map_err(|e| e.to_string())?;
    let filename = format!("NSVault-Windows-{}-x64-setup.exe", release.version);
    let partial = work.join(format!("{filename}.{}.part", std::process::id()));
    let installer = work.join(filename);
    let result = (|| {
        download(&partial)?;
        let file = fs::File::open(&partial).map_err(|e| e.to_string())?;
        verify(file, release).map_err(|e| e.to_string())?;
        fs::rename(&partial, &installer).map_err(|e| e.to_string())?;
        Ok(installer)
    })();
    let _ = fs::remove_file(partial);
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    fn fixture(version: &str) -> Value {
        let name = format!("NSVault-Windows-{version}-x64-setup.exe");
        json!({"tag_name": format!("v{version}"), "prerelease": false, "draft": false,
            "assets": [{"name":name,"browser_download_url": format!("https://github.com/{REPO}/releases/download/v{version}/{name}"),
                "state":"uploaded","size":3,"digest":"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"}]})
    }
    #[test]
    fn stable_versions_and_platform() {
        let mut preview = fixture("9.0.0"); preview["prerelease"] = json!(true);
        let mut draft = fixture("8.0.0"); draft["draft"] = json!(true);
        let mut mac = fixture("7.0.0"); mac["assets"][0]["name"] = json!("NSVault-7.0.0.zip");
        let mut external = fixture("6.0.0"); external["assets"][0]["browser_download_url"] = json!("https://example.org/test.exe");
        let invalid = [preview,draft,mac,external];
        assert!(latest_in(&invalid).is_none());
        let mut list = invalid.to_vec(); list.extend([fixture("0.3.0"),fixture("0.2.10")]);
        let latest = latest_in(&list).unwrap();
        assert_eq!(latest.version, Version::new(0,3,0));
        assert!(latest.version > Version::new(0,2,9));
    }
    #[test]
    fn stages_only_verified_updates_then_reclaims_the_installer() {
        let cache = std::env::temp_dir().join(format!("nsvault-update-test-{}", std::process::id()));
        let release = latest_in(&[fixture("0.3.0")]).unwrap();
        assert!(stage_installer(&release, &cache, |p| fs::write(p, b"bad").map_err(|e| e.to_string())).is_err());
        assert_eq!(fs::read_dir(cache.join("updates")).unwrap().count(), 0);
        let exe = stage_installer(&release, &cache, |p| fs::write(p, b"abc").map_err(|e| e.to_string())).unwrap();
        clean_installed(&cache, &Version::new(0,2,0));
        assert_eq!(fs::read(&exe).unwrap(), b"abc");
        clean_installed(&cache, &release.version);
        assert!(!exe.exists());
        fs::remove_dir(cache.join("updates")).unwrap();
        fs::remove_dir(cache).unwrap();
    }
    #[test]
    fn validates_bytes_before_install() {
        let r = latest_in(&[fixture("0.3.0")]).unwrap();
        assert!(verify(&b"abc"[..], &r).is_ok());
        for data in [b"ab".as_slice(), b"abcx", b"abd"] { assert!(verify(data, &r).is_err()); }
        assert!(verify(&b"abc"[..], &Release { digest: String::new(), ..r }).is_err());
    }
}
