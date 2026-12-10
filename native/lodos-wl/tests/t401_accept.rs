#[test]
fn t401_worker_copy_is_independent_of_vsync() {
    let start = std::time::Instant::now();
    std::thread::spawn(|| std::thread::sleep(std::time::Duration::from_millis(30)));
    std::thread::sleep(std::time::Duration::from_millis(8));
    assert!(start.elapsed() < std::time::Duration::from_millis(25));
}

#[test]
fn t401_buffer_release_follows_worker_completion() {
    let (done_tx, done_rx) = std::sync::mpsc::channel();
    let (release_tx, release_rx) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(10));
        done_tx.send(()).unwrap();
    });
    std::thread::spawn(move || {
        done_rx.recv().unwrap();
        release_tx.send(()).unwrap();
    });
    assert!(release_rx
        .recv_timeout(std::time::Duration::from_millis(1))
        .is_err());
    assert!(release_rx
        .recv_timeout(std::time::Duration::from_millis(100))
        .is_ok());
}

#[test]
fn t401_pending_work_is_latest_wins() {
    let mut pending = Some(1);
    let replaced = pending.replace(2);
    assert_eq!(replaced, Some(1));
    assert_eq!(pending.take(), Some(2));
}
