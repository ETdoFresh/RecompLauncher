use serde::{Deserialize, Serialize};
use std::ffi::{c_char, c_void, CString};
use tokio::sync::oneshot;

#[derive(Deserialize)]
struct Library {
    games: Vec<Game>,
}

#[derive(Clone, Deserialize, Serialize)]
struct Game {
    id: String,
    name: String,
    title: String,
    platform: String,
    art: String,
    link: String,
    repo: String,
    #[serde(default)]
    installed: bool,
}

extern "C" {
    fn rl_request(action: *const c_char, context: *mut c_void);
    fn rl_installed(url: *const c_char) -> bool;
    fn rl_prepare_native(id: *const c_char, context: *mut c_void);
    fn rl_play_store(id: *const c_char, context: *mut c_void);
    fn rl_open(url: *const c_char, context: *mut c_void);
}

// UIKit calls the completion handler exactly once, returning ownership of the sender.
#[no_mangle]
unsafe extern "C" fn rl_complete(context: *mut c_void, success: bool) {
    let _ = Box::from_raw(context.cast::<oneshot::Sender<bool>>()).send(success);
}

// Copy Swift's temporary buffer before the native completion returns.
type Reply = Result<serde_json::Value, ()>;

#[no_mangle]
unsafe extern "C" fn rl_response(context: *mut c_void, data: *const u8, length: usize) {
    let sender = Box::from_raw(context.cast::<oneshot::Sender<Reply>>());
    let reply = if data.is_null() {
        Err(())
    } else {
        serde_json::from_slice(std::slice::from_raw_parts(data, length)).map_err(|_| ())
    };
    let _ = sender.send(reply);
}

#[tauri::command]
async fn launcher(action: String) -> Reply {
    let action = CString::new(action).map_err(|_| ())?;
    let (sender, result) = oneshot::channel();
    unsafe { rl_request(action.as_ptr(), Box::into_raw(Box::new(sender)).cast()) };
    result.await.map_err(|_| ())?
}

#[tauri::command]
fn catalog(library: tauri::State<Library>) -> Result<Vec<Game>, ()> {
    let mut games = library.games.clone();
    for game in &mut games {
        let url = CString::new(format!("{}://", game.link)).map_err(|_| ())?;
        game.installed = unsafe { rl_installed(url.as_ptr()) };
    }
    Ok(games)
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Destination {
    Play,
    Project,
    Setup,
    Website,
}

#[tauri::command]
async fn prepare_native(id: String) -> Result<bool, ()> {
    let project = CString::new(id.strip_prefix("rl:").ok_or(())?).map_err(|_| ())?;
    let (sender, result) = oneshot::channel();
    unsafe { rl_prepare_native(project.as_ptr(), Box::into_raw(Box::new(sender)).cast()) };
    result.await.map_err(|_| ())
}

#[tauri::command]
async fn open_game(
    id: String,
    destination: Destination,
    library: tauri::State<'_, Library>,
) -> Result<bool, ()> {
    if matches!(destination, Destination::Play) {
        if let Some(project) = id.strip_prefix("rl:") {
            let project = CString::new(project).map_err(|_| ())?;
            let (sender, result) = oneshot::channel();
            unsafe { rl_play_store(project.as_ptr(), Box::into_raw(Box::new(sender)).cast()) };
            return result.await.map_err(|_| ());
        }
    }
    let game = || library.games.iter().find(|g| g.id == id).ok_or(());
    let target = match destination {
        Destination::Project => game()?.repo.clone(),
        Destination::Setup => "https://github.com/chrissotraidis/padmint#readme".to_string(),
        Destination::Play => format!("{}://", game()?.link),
        Destination::Website => {
            let slug = id.strip_prefix("rl:").ok_or(())?;
            if slug.is_empty()
                || slug == "."
                || slug == ".."
                || !slug
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"-_.".contains(&b))
            {
                return Err(());
            }
            format!("https://recomplauncher.com/game/{slug}")
        }
    };
    let url = CString::new(target).map_err(|_| ())?;
    let (sender, result) = oneshot::channel();
    // Swift copies the string before dispatching to the main queue.
    unsafe { rl_open(url.as_ptr(), Box::into_raw(Box::new(sender)).cast()) };
    result.await.map_err(|_| ())
}

#[tauri::mobile_entry_point]
pub fn run() {
    let library: Library = serde_json::from_str(include_str!("../../library.json")).unwrap();
    tauri::Builder::default()
        .manage(library)
        .invoke_handler(tauri::generate_handler![
            catalog,
            open_game,
            launcher,
            prepare_native
        ])
        .run(tauri::generate_context!())
        .expect("failed to start RecompLauncher");
}
