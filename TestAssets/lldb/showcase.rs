// A Rust program for exercising Archer under LLDB: structs, enums with data, Vec,
// String, HashMap, Option/Result, trait objects, recursion and threads.
//
// Good places to stop: showcase::collatz (loop), showcase::depth (recursion),
// the closure passed to thread::spawn.

use std::collections::HashMap;
use std::fmt;
use std::thread;

#[derive(Debug, Clone, Copy, PartialEq)]
struct Vec2 {
    x: f32,
    y: f32,
}

#[derive(Debug)]
enum Command {
    Move(Vec2),
    Say { text: String, loud: bool },
    Wait(u32),
    Quit,
}

trait Describe {
    fn describe(&self) -> String;
}

impl Describe for Command {
    fn describe(&self) -> String {
        match self {
            Command::Move(to) => format!("move to ({}, {})", to.x, to.y),
            Command::Say { text, loud } if *loud => text.to_uppercase(),
            Command::Say { text, .. } => text.clone(),
            Command::Wait(ms) => format!("wait {ms} ms"),
            Command::Quit => "quit".to_string(),
        }
    }
}

impl fmt::Display for Vec2 {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "<{:.1}, {:.1}>", self.x, self.y)
    }
}

fn collatz(mut n: u64) -> u32 {
    let mut steps = 0;
    while n != 1 {
        n = if n % 2 == 0 { n / 2 } else { 3 * n + 1 };
        steps += 1;
    }
    steps
}

fn depth(level: u32, trail: &mut Vec<u32>) -> u32 {
    trail.push(level);
    if level == 0 {
        return 0;
    }
    1 + depth(level - 1, trail)
}

fn parse_port(text: &str) -> Result<u16, String> {
    text.parse::<u16>().map_err(|error| format!("bad port {text:?}: {error}"))
}

fn main() {
    let commands = vec![
        Command::Move(Vec2 { x: 1.0, y: 2.5 }),
        Command::Say { text: "hello".into(), loud: true },
        Command::Wait(250),
        Command::Say { text: "quietly".into(), loud: false },
        Command::Quit,
    ];
    let boxed: Vec<Box<dyn Describe>> = commands.into_iter().map(|c| Box::new(c) as Box<dyn Describe>).collect();
    for command in &boxed {
        println!("{}", command.describe());
    }

    let mut longest = (0u64, 0u32);
    for n in 1..30u64 {
        let steps = collatz(n);
        if steps > longest.1 {
            longest = (n, steps);
        }
    }
    println!("longest collatz below 30: {} ({} steps)", longest.0, longest.1);

    let mut trail = Vec::new();
    let reached = depth(6, &mut trail);
    println!("depth {reached}, trail {trail:?}");

    let mut words: HashMap<&str, usize> = HashMap::new();
    for word in "the quick brown fox jumps over the lazy dog the end".split_whitespace() {
        *words.entry(word).or_default() += 1;
    }
    let the = words.get("the").copied();
    println!("'the' appears {:?} times", the);

    let good = parse_port("1234");
    let bad = parse_port("99999");
    println!("{good:?} / {bad:?}");

    let point = Vec2 { x: 3.0, y: -4.0 };
    let length = (point.x * point.x + point.y * point.y).sqrt();
    println!("{point} has length {length}");

    let handles: Vec<_> = (0..3)
        .map(|id| {
            thread::spawn(move || {
                let total: u64 = (1..=10_000u64).filter(|n| n % (id + 2) == 0).sum();
                println!("thread {id}: {total}");
                total
            })
        })
        .collect();
    let totals: Vec<u64> = handles.into_iter().map(|h| h.join().unwrap()).collect();
    eprintln!("totals {totals:?}");
}
