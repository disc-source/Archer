// A C++ program for exercising Archer under LLDB: classes with virtual methods,
// templates, standard containers (vector, map, string, optional, unique_ptr),
// lambdas, an exception that is thrown and caught, and a std::thread.
//
// Good places to stop: Inventory::restock, Matrix::multiply, the catch block.

#include <cstdint>
#include <iostream>
#include <map>
#include <memory>
#include <optional>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

namespace archer::demo {

class Animal {
public:
    explicit Animal(std::string name) : name_(std::move(name)) {}
    virtual ~Animal() = default;
    virtual std::string speak() const = 0;
    const std::string &name() const { return name_; }

private:
    std::string name_;
};

class Dog final : public Animal {
public:
    using Animal::Animal;
    std::string speak() const override { return name() + " says woof"; }
};

class Cat final : public Animal {
public:
    Cat(std::string name, int lives) : Animal(std::move(name)), lives_(lives) {}
    std::string speak() const override { return name() + " says meow (" + std::to_string(lives_) + " lives)"; }

private:
    int lives_;
};

template <typename T, std::size_t N>
struct Matrix {
    T cells[N][N]{};

    static Matrix identity() {
        Matrix m;
        for (std::size_t i = 0; i < N; ++i) m.cells[i][i] = T(1);
        return m;
    }

    Matrix multiply(const Matrix &other) const {
        Matrix result;
        for (std::size_t row = 0; row < N; ++row) {
            for (std::size_t col = 0; col < N; ++col) {
                T sum{};
                for (std::size_t k = 0; k < N; ++k) sum += cells[row][k] * other.cells[k][col];
                result.cells[row][col] = sum;
            }
        }
        return result;
    }
};

class Inventory {
public:
    void restock(const std::string &item, int count) {
        auto &stock = stock_[item];
        stock += count;
        history_.push_back(item + " +" + std::to_string(count));
    }

    void take(const std::string &item, int count) {
        auto it = stock_.find(item);
        if (it == stock_.end() || it->second < count) {
            throw std::runtime_error("not enough " + item);
        }
        it->second -= count;
        history_.push_back(item + " -" + std::to_string(count));
    }

    std::optional<int> count(const std::string &item) const {
        auto it = stock_.find(item);
        if (it == stock_.end()) return std::nullopt;
        return it->second;
    }

    const std::vector<std::string> &history() const { return history_; }

private:
    std::map<std::string, int> stock_;
    std::vector<std::string> history_;
};

} // namespace archer::demo

int main() {
    using namespace archer::demo;

    std::vector<std::unique_ptr<Animal>> animals;
    animals.push_back(std::make_unique<Dog>("Rex"));
    animals.push_back(std::make_unique<Cat>("Tom", 9));
    for (const auto &animal : animals) {
        std::cout << animal->speak() << '\n';
    }

    Matrix<int, 3> m;
    int seed = 1;
    for (auto &row : m.cells)
        for (auto &cell : row) cell = seed++;
    auto product = m.multiply(Matrix<int, 3>::identity());
    std::cout << "m[2][2] = " << product.cells[2][2] << '\n';

    Inventory inventory;
    inventory.restock("apples", 5);
    inventory.restock("pears", 2);
    inventory.take("apples", 3);
    try {
        inventory.take("pears", 10);
    } catch (const std::exception &error) {
        std::cerr << "caught: " << error.what() << '\n';
    }
    std::optional<int> apples = inventory.count("apples");
    std::optional<int> plums = inventory.count("plums");
    std::cout << "apples: " << apples.value_or(-1) << ", plums: " << plums.value_or(-1) << '\n';

    std::uint64_t total = 0;
    auto accumulate = [&total](int from, int to) {
        for (int i = from; i < to; ++i) total += static_cast<std::uint64_t>(i) * i;
    };
    std::thread background(accumulate, 0, 1000);
    background.join();
    std::cout << "sum of squares: " << total << '\n';

    for (const auto &entry : inventory.history()) std::cout << "  " << entry << '\n';
    return 0;
}
