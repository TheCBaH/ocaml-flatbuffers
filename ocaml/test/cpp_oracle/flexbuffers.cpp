// Verifies the OCaml builder's FlexBuffers with upstream, and rebuilds them
// with upstream's builder, which must write the same bytes.
#include <cstdio>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

#include "flatbuffers/flexbuffers.h"

namespace {

void Copy(flexbuffers::Builder &b, flexbuffers::Reference r);

// Upstream's IndirectDouble takes 4 bytes for a value a float holds, but writes
// the low half of the double there.
void Indirect(flexbuffers::Builder &b, double d) {
  if (static_cast<float>(d) == d) {
    b.IndirectFloat(static_cast<float>(d));
  } else {
    b.IndirectDouble(d);
  }
}

template<typename V> void Elements(flexbuffers::Builder &b, const V &v) {
  for (size_t i = 0; i < v.size(); i++) Copy(b, v[i]);
}

void Copy(flexbuffers::Builder &b, flexbuffers::Reference r) {
  switch (r.GetType()) {
    case flexbuffers::FBT_NULL: b.Null(); break;
    case flexbuffers::FBT_BOOL: b.Bool(r.AsBool()); break;
    case flexbuffers::FBT_INT: b.Int(r.AsInt64()); break;
    case flexbuffers::FBT_UINT: b.UInt(r.AsUInt64()); break;
    case flexbuffers::FBT_FLOAT: b.Double(r.AsDouble()); break;
    case flexbuffers::FBT_INDIRECT_INT: b.IndirectInt(r.AsInt64()); break;
    case flexbuffers::FBT_INDIRECT_UINT: b.IndirectUInt(r.AsUInt64()); break;
    case flexbuffers::FBT_INDIRECT_FLOAT: Indirect(b, r.AsDouble()); break;
    case flexbuffers::FBT_KEY: b.Key(r.AsKey()); break;
    case flexbuffers::FBT_STRING: {
      auto s = r.AsString();
      b.String(s.c_str(), s.length());
      break;
    }
    case flexbuffers::FBT_BLOB: {
      auto blob = r.AsBlob();
      b.Blob(blob.data(), blob.size());
      break;
    }
    case flexbuffers::FBT_MAP: {
      auto start = b.StartMap();
      auto keys = r.AsMap().Keys();
      auto values = r.AsMap().Values();
      for (size_t i = 0; i < keys.size(); i++) {
        b.Key(keys[i].AsKey());
        Copy(b, values[i]);
      }
      b.EndMap(start);
      break;
    }
    case flexbuffers::FBT_VECTOR: {
      auto start = b.StartVector();
      Elements(b, r.AsVector());
      b.EndVector(start, false, false);
      break;
    }
    default: {
      auto start = b.StartVector();
      const bool fixed = r.IsFixedTypedVector();
      if (fixed) {
        Elements(b, r.AsFixedTypedVector());
      } else {
        Elements(b, r.AsTypedVector());
      }
      b.EndVector(start, true, fixed);
      break;
    }
  }
}

// Random_objects.Flex.document, with its keys in the same order.
void Document(flexbuffers::Builder &b) {
  b.Map([&]() {
    b.Int("zeta", 1);
    b.Int("alpha", -300);
    b.Bool("yes", true);
    b.Key("nothing");
    b.Null();
    b.UInt("big", ~0ULL);
    b.Double("half", 1.5);
    b.Double("tenth", 0.1);
    b.String("greeting", "h\xc3\xa9llo");
    b.Key("blob");
    b.Blob("\0\1M", 3);
    b.Vector("vec", [&]() {
      b.Int(100000);
      b.String("two");
      b.Map([&]() {
        b.Key("zeta");
        b.Null();
      });
    });
    b.TypedVector("ints", [&]() {
      b.Int(1);
      b.Int(-70000);
    });
    b.TypedVector("uints", [&]() { b.UInt(3); });
    b.TypedVector("floats", [&]() {
      b.Double(0.5);
      b.Double(1e300);
    });
    b.TypedVector("bools", [&]() {
      b.Bool(true);
      b.Bool(false);
    });
    b.TypedVector("keys", [&]() {
      b.Key("zeta");
      b.Key("q");
    });
    auto start = b.StartVector("pair");
    b.Int(1);
    b.Int(2);
    b.EndVector(start, true, true);
    start = b.StartVector("triple");
    b.UInt(1);
    b.UInt(2);
    b.UInt(300);
    b.EndVector(start, true, true);
    start = b.StartVector("quad");
    b.Double(0);
    b.Double(1);
    b.Double(-2.5);
    b.Double(3);
    b.EndVector(start, true, true);
    b.IndirectInt("indirect_int", 0x100000000LL);
    b.IndirectUInt("indirect_uint", 70000);
    b.Key("indirect_float");
    Indirect(b, 2.5);
    b.String("long", std::string(300, 'x'));
    b.Int("after", 2);
  });
}

}  // namespace

int main(int argc, char **argv) {
  for (int i = 1; i < argc; i++) {
    const std::string path = argv[i];
    std::ifstream in(path, std::ios::binary);
    const std::vector<uint8_t> buf((std::istreambuf_iterator<char>(in)),
                                   std::istreambuf_iterator<char>());
    std::vector<uint8_t> reuse;
    if (!flexbuffers::VerifyBuffer(buf.data(), buf.size(), &reuse)) {
      std::fprintf(stderr, "%s: upstream verification failed\n", path.c_str());
      return 1;
    }
    const auto name = path.substr(path.find_last_of('/') + 1);
    // Upstream's builder cannot write empty typed vectors.
    if (name == "empty_typed") continue;
    flexbuffers::Builder b(512, name == "shared"
                                    ? flexbuffers::BUILDER_FLAG_SHARE_KEYS_AND_STRINGS
                                    : flexbuffers::BUILDER_FLAG_SHARE_KEYS);
    if (name == "document") {
      Document(b);
    } else {
      Copy(b, flexbuffers::GetRoot(buf));
    }
    b.Finish();
    if (b.GetBuffer() != buf) {
      std::fprintf(stderr, "%s: upstream writes different bytes\n",
                   path.c_str());
      return 1;
    }
  }
  return 0;
}
