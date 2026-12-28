#include <algorithm>
#include <iostream>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>
int main() {
  std::map<std::string, int> m;
  for (int i = 0; i < 1000; i++)
    m["k" + std::to_string(i % 37)] += i;
  std::vector<double> v;
  for (auto &k : m)
    v.push_back(k.second * 0.5);
  std::sort(v.rbegin(), v.rend());
  std::cout << v[0] << " " << m.size() << "\n";
  try {
    throw std::runtime_error("boom");
  } catch (std::exception &e) {
    std::cout << e.what() << "\n";
  }
  int x = 0;
  std::thread t([&] { x = 5; });
  t.join();
  std::ostringstream o;
  o << x << ' ' << 1.0 / 3;
  std::cout << o.str() << std::endl;
  try {
    std::vector<int>(3).at(9);
  } catch (std::out_of_range &) {
    std::cout << "oor\n";
  }
}
