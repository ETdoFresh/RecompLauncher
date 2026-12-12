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
    fn rl_installed(url: *const c_char) -> bool;
    fn rl_open(url: *const c_char, context: *mut c_void);
}

// UIKit calls the completion handler exactly once, returning ownership of the sender.
#[no_mangle]
unsafe extern "C" fn rl_complete(context: *mut c_void, success: bool) {
    let _ = Box::from_raw(context.cast::<oneshot::Sender<bool>>()).send(success);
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
}

#[tauri::command]
async fn open_game(
    id: String,
    destination: Destination,
    library: tauri::State<'_, Library>,
) -> Result<bool, ()> {
    let game = library.games.iter().find(|g| g.id == id).ok_or(())?;
    let target = match destination {
        Destination::Project => game.repo.clone(),
        Destination::Setup => "https://github.com/chrissotraidis/padmint#readme".to_string(),
        Destination::Play => format!("{}://", game.link),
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
        .invoke_handler(tauri::generate_handler![catalog, open_game])
        .run(tauri::generate_context!())
        .expect("failed to start RecompLauncher");
}
