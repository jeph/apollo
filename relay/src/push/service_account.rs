use std::fs;
use std::path::Path;
use std::sync::Arc;
use std::time::Duration;

use jsonwebtoken::EncodingKey;
use reqwest::Client;
use reqwest::redirect::Policy;
use serde::Deserialize;

use super::auth::GoogleAuth;
use super::domain::PushSender;
use super::fcm::FcmSender;

#[derive(Deserialize)]
struct ServiceAccount {
    #[serde(rename = "type")]
    kind: String,
    project_id: String,
    client_email: String,
    private_key: String,
}

pub fn from_service_account(path: &Path) -> Result<Arc<dyn PushSender>, &'static str> {
    let bytes = fs::read(path).map_err(|_| "cannot read service account file")?;
    let account: ServiceAccount =
        serde_json::from_slice(&bytes).map_err(|_| "invalid service account JSON")?;
    if account.kind != "service_account"
        || account.project_id.is_empty()
        || !account
            .project_id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-')
        || !account.client_email.contains('@')
    {
        return Err("invalid service account identity");
    }
    let key = EncodingKey::from_rsa_pem(account.private_key.as_bytes())
        .map_err(|_| "invalid service account RSA key")?;
    let client = Client::builder()
        .https_only(true)
        .timeout(Duration::from_secs(5))
        .redirect(Policy::none())
        .build()
        .map_err(|_| "could not initialize HTTPS client")?;
    let auth = GoogleAuth::new(client.clone(), account.client_email, key);
    Ok(Arc::new(FcmSender::new(client, auth, &account.project_id)))
}
