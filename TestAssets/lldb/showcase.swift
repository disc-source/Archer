// A Swift program for exercising Archer under LLDB: structs, classes, enums with
// associated values, optionals, arrays, dictionaries, closures, generics and a
// detached thread.
//
// Good places to stop: Account.deposit, fibonacci (recursion), the reduce closure.

import Foundation

enum Transaction: CustomStringConvertible {
    case deposit(amount: Int)
    case withdrawal(amount: Int, reason: String?)
    case fee

    var description: String {
        switch self {
        case .deposit(let amount): return "deposit \(amount)"
        case .withdrawal(let amount, let reason): return "withdraw \(amount) (\(reason ?? "no reason"))"
        case .fee: return "fee"
        }
    }
}

final class Account {
    let owner: String
    private(set) var balance: Int = 0
    private(set) var log: [Transaction] = []

    init(owner: String) {
        self.owner = owner
    }

    func deposit(_ amount: Int) {
        balance += amount
        log.append(.deposit(amount: amount))
    }

    func withdraw(_ amount: Int, reason: String? = nil) -> Bool {
        guard amount <= balance else { return false }
        balance -= amount
        log.append(.withdrawal(amount: amount, reason: reason))
        return true
    }
}

struct Stack<Element> {
    private var items: [Element] = []
    mutating func push(_ item: Element) { items.append(item) }
    mutating func pop() -> Element? { items.popLast() }
    var count: Int { items.count }
}

func fibonacci(_ n: Int) -> Int {
    n < 2 ? n : fibonacci(n - 1) + fibonacci(n - 2)
}

let account = Account(owner: "Ada")
account.deposit(100)
account.deposit(50)
let ok = account.withdraw(30, reason: "books")
let tooMuch = account.withdraw(1_000)
print("\(account.owner): balance \(account.balance), ok=\(ok), tooMuch=\(tooMuch)")
for entry in account.log {
    print("  \(entry)")
}

var stack = Stack<String>()
["alpha", "beta", "gamma"].forEach { stack.push($0) }
let top = stack.pop()
print("popped \(top ?? "nil"), \(stack.count) left")

let scores: [String: Int] = ["ada": 92, "grace": 88, "linus": 75]
let best = scores.max { $0.value < $1.value }
let total = scores.values.reduce(0) { partial, score in
    partial + score
}
print("best \(best?.key ?? "-"), total \(total)")

let fib = fibonacci(12)
print("fibonacci(12) = \(fib)")

let done = DispatchSemaphore(value: 0)
Thread.detachNewThread {
    let squares = (1...100).map { $0 * $0 }
    print("sum of squares \(squares.reduce(0, +))")
    done.signal()
}
done.wait()
FileHandle.standardError.write("finished\n".data(using: .utf8)!)
