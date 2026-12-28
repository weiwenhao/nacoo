//! What the system told, until the app takes it.

use std::cell::{Cell, RefCell};
use std::collections::VecDeque;
use std::rc::Rc;
use std::time::Instant;

use cpui::Waker;

use crate::mac::{self, Event};

type Modal = Box<dyn FnOnce() -> Event>;

#[derive(Default)]
pub struct Inbox {
    events: RefCell<VecDeque<Event>>,
    /// When `Event::Tick` is wanted.
    due: Cell<Option<Instant>>,
    modal: Cell<Option<Modal>>,
}

impl Inbox {
    /// The library's events wake the loop; they are taken over before it sleeps again, and the
    /// app is woken for them.
    pub fn listen(self: &Rc<Inbox>, waker: Waker) {
        let inbox = Rc::clone(self);
        mac::before_sleep(move || {
            let told = inbox.modal.take().map(|modal| modal());
            let mut events = inbox.events.borrow_mut();
            let had = events.len();
            events.extend(told);
            events.extend(std::iter::from_fn(mac::next));
            if inbox.due.get().is_some_and(|due| due <= Instant::now()) {
                inbox.due.set(None);
                events.push_back(Event::Tick);
            }
            if events.len() > had {
                waker.wake();
            }
        });
    }

    pub fn next(&self) -> Option<Event> {
        self.events.borrow_mut().pop_front()
    }

    /// Has the app told when it is `due`.
    pub fn tick(&self, due: Instant) {
        if self.due.replace(Some(due)) != Some(due) {
            let left = due.saturating_duration_since(Instant::now());
            mac::tick(left.as_millis() as i32 + 1);
        }
    }

    /// Runs what has a loop of its own, as a menu of the system does: not within a frame. What it
    /// ends with comes as an event.
    pub fn after(&self, modal: impl FnOnce() -> Event + 'static) {
        self.modal.set(Some(Box::new(modal)));
    }
}
