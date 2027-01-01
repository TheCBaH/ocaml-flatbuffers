/*
 * Copyright 2021 Google Inc. All rights reserved.
 * OCaml implementation by dmitrig, 2022-2023.
 * Modified by Vladimir N. Silyaev, 2026.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "bfbs_gen_ocaml.h"

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <iterator>
#include <map>
#include <memory>
#include <queue>
#include <set>
#include <string>
#include <unordered_set>
#include <vector>

// Ensure no includes to flatc internals. bfbs_gen.h and generator.h are OK.
#include "bfbs_gen.h"
#include "bfbs_namer.h"

// The intermediate representation schema.
#include "flatbuffers/flexbuffers.h"
#include "flatbuffers/idl.h"
#include "flatbuffers/reflection.h"
#include "flatbuffers/reflection_generated.h"
#include "flatbuffers/util.h"

namespace flatbuffers {
namespace {

// To reduce typing
namespace r = ::reflection;

// Schema text made safe to place in an OCaml comment, where string literals,
// quoted strings and nested comments are still lexed.
std::string CommentText(std::string text) {
  if (std::count(text.begin(), text.end(), '"') % 2 != 0 ||
      text.find('\\') != std::string::npos ||
      text.find("'\"'") != std::string::npos) {
    std::replace(text.begin(), text.end(), '"', '\'');
  }
  auto opens_quoted_string = [&](size_t i) {
    bool extension = false;
    while (i < text.size() && text[i] == '%') { extension = true; ++i; }
    while (i < text.size() &&
           (std::isalnum(static_cast<unsigned char>(text[i])) ||
            text[i] == '_' || text[i] == '.' || (extension && text[i] == ' '))) {
      ++i;
    }
    return i < text.size() && text[i] == '|';
  };
  std::string result;
  for (size_t i = 0; i < text.size(); ++i) {
    const char c = text[i];
    const char prev = result.empty() ? '\0' : result.back();
    if ((prev == '(' && c == '*') || (prev == '*' && c == ')')) result += ' ';
    result += c;
    if (c == '{' && opens_quoted_string(i + 1)) result += ' ';
  }
  return result;
}

std::string StringLiteral(const std::string &value) {
  std::string result = "\"";
  for (const char c : value) {
    const auto byte = static_cast<unsigned char>(c);
    if (c == '"' || c == '\\') {
      result += '\\';
      result += c;
    } else if (byte < 32 || byte >= 127) {
      char escape[5];
      snprintf(escape, sizeof(escape), "\\%03u", static_cast<unsigned>(byte));
      result += escape;
    } else {
      result += c;
    }
  }
  return result + "\"";
}

// The first name declared twice within one signature of the interface. OCaml
// rejects most of these, but silently lets a value shadow an earlier one.
std::string FindCollision(const std::string &intf) {
  std::vector<std::set<std::string>> scopes(1);
  std::set<std::string> variants;
  size_t begin = 0;
  int comment_depth = 0;
  while (begin < intf.size()) {
    size_t end = intf.find('\n', begin);
    if (end == std::string::npos) end = intf.size();
    const std::string line = intf.substr(begin, end - begin);
    begin = end + 1;

    const bool in_comment = comment_depth > 0;
    for (size_t i = 0; i + 1 < line.size(); ++i) {
      if (line[i] == '(' && line[i + 1] == '*') ++comment_depth, ++i;
      else if (line[i] == '*' && line[i + 1] == ')') --comment_depth, ++i;
    }
    if (in_comment) continue;

    std::vector<std::string> words;
    size_t at = 0;
    while ((at = line.find_first_not_of(' ', at)) != std::string::npos) {
      const size_t stop = line.find(' ', at);
      words.push_back(line.substr(at, stop - at));
      if (stop == std::string::npos) break;
      at = stop;
    }
    if (words.empty()) continue;
    if (words[0] == "end") {
      if (scopes.size() > 1) scopes.pop_back();
      continue;
    }
    if (words.size() < 2) continue;

    std::string kind = words[0];
    std::string name = words[1];
    if (kind == "|") {
      if (!variants.insert(name).second) return name;
      continue;
    }
    if (kind == "type") variants.clear();
    if (kind == "and") kind = "module";
    if (kind == "module" && name == "rec" && words.size() > 2) name = words[2];
    if (kind != "val" && kind != "type" && kind != "module") continue;
    if (!scopes.back().insert(kind + " " + name).second) return name;
    if (words.back() == "sig" ||
        (words.size() > 2 && words[words.size() - 2] == "(*" &&
         line.find(": sig") != std::string::npos)) {
      scopes.emplace_back();
    }
  }
  return "";
}

std::set<std::string> OCamlKeywords() {
  return { // OCaml reserved words
           "and",     "as",         "assert",    "asr",         "begin",
           "class",   "constraint", "do",        "done",        "downto",
           "else",    "end",        "exception", "external",    "false",
           "for",     "fun",        "function",  "functor",     "if",
           "in",      "include",    "inherit",   "initializer", "land",
           "lazy",    "let",        "lor",       "lsl",         "lsr",
           "lxor",    "match",      "method",    "mod",         "module",
           "mutable", "new",        "nonrec",    "object",      "of",
           "open",    "or",         "private",   "rec",         "sig",
           "struct",  "then",       "to",        "true",        "try",
           "type",    "val",        "virtual",   "when",        "while",
           "with",
           // Generator-synthesized identifiers (snake_case — fields/functions)
           "obj", "unpack", "pack", "to_string", "extension", "identifier",
           "root", "finish_buf", "has_identifier", "lookup_by_key",
           "finish_view", "verify", "root_verified", "root_mut", "create", "default_obj",
           // Modules the generated code refers to
           "Array", "Flatbuffers", "Int64", "List", "Option", "Stdlib", "String",
           // Generator-synthesized identifiers (UpperCamel — modules)
           "Rt", "Builder", "Vector", "Vector64", "Verify", "Verifier",
           "Struct", "Union" };
}

Namer::Config OCamlDefaultConfig() {
  return { /*types=*/Case::kSnake2,
           /*constants=*/Case::kSnake2,
           /*methods=*/Case::kSnake2,
           /*functions=*/Case::kSnake2,
           /*fields=*/Case::kSnake2,
           /*variables=*/Case::kSnake2,
           /*variants=*/Case::kSnake2,
           /*enum_variant_seperator=*/"",
           /*escape_keywords=*/Namer::Config::Escape::AfterConvertingCase,
           /*namespaces=*/Case::kUpperCamel,
           /*namespace_seperator=*/".",
           /*object_prefix=*/"",
           /*object_suffix=*/"",
           /*keyword_prefix=*/"",
           /*keyword_suffix=*/"_",
           /*keywords_casing=*/Namer::Config::KeywordsCasing::CaseSensitive,
           /*filenames=*/Case::kSnake2,
           /*directories=*/Case::kKeep,
           /*output_path=*/"",
           /*filename_suffix=*/"",
           /*filename_extension=*/".ml" };
}

class OCamlBfbsGenerator : public BaseBfbsGenerator {
 public:
  explicit OCamlBfbsGenerator(const std::string &flatc_version)
      : BaseBfbsGenerator(),
        root_node_(),
        ident_counter_(0),
        verify_counter_(0),
        enum_reader_idents_(),
        union_vector_reader_idents_(),
        verify_idents_(),
        flatc_version_(flatc_version),
        namer_(OCamlDefaultConfig(), OCamlKeywords()) {}

  Status GenerateFromSchema(const r::Schema *schema,
                            const CodeGenOptions &options) FLATBUFFERS_OVERRIDE {
    options_ = options;
    const auto bad_nested = FindBadNestedRoot();
    if (!bad_nested.empty()) {
      status_detail = ": nested_flatbuffer does not name a table, " + bad_nested;
      return ERROR;
    }
    // One generator serves every schema of a flatc run.
    root_node_ = {};
    ident_counter_ = 0;
    verify_counter_ = 0;
    current_.clear();
    enum_reader_idents_.clear();
    union_vector_reader_idents_.clear();
    verify_idents_.clear();
    output_file_.clear();
    external_.clear();
    aliases_.clear();
    if (options_.ocaml_module_per_file && !SplitByFile()) return ERROR;
    // build single module tree for the definitions to emit
    ForAllObjects(schema->objects(), [&](const r::Object *object) {
      if (IsExternal(object->name()->str())) return;
      auto node = AddNode(object->name()->str());
      node->object = object;
    });
    ForAllEnums(schema->enums(), [&](const r::Enum *enum_def) {
      if (IsExternal(enum_def->name()->str())) return;
      auto node = AddNode(enum_def->name()->str());
      node->enum_def = enum_def;
    });
    if (options_.ocaml_module_per_file) NameExternals();

    std::string intf, impl;
    EmitCodeHeader(intf, impl);

    // generate out-of-line definitions to avoid references between modules
    GenerateStructSetFns(impl);
    GenerateUnionReadFns(impl);
    if (!options_.ocaml_no_verifier) GenerateVerifyFns(impl);

    // generate user-facing modules
    EmitCode(intf, impl);

    std::string collision = FindCollision(intf);
    if (collision.empty()) collision = FindUnionMemberCollision();
    if (!collision.empty()) {
      status_detail = ": OCaml name collision: " + collision;
      return ERROR;
    }

    WriteFiles(intf, impl);
    return OK;
  }

  using BaseBfbsGenerator::GenerateCode;

  Status GenerateCode(const Parser &parser, const std::string &path,
                      const std::string &filename) FLATBUFFERS_OVERRIDE {
    (void)parser;
    (void)path;
    (void)filename;
    // Suppress unused-function warnings from bfbs_gen.h
    (void)IsSingleByte;
    (void)IsVector;
    return NOT_IMPLEMENTED;
  }

  Status GenerateMakeRule(const Parser &parser, const std::string &path,
                          const std::string &filename,
                          std::string &output) override {
    (void)parser;
    (void)path;
    (void)filename;
    (void)output;
    return Status::NOT_IMPLEMENTED;
  }

  Status GenerateGrpcCode(const Parser &parser, const std::string &path,
                          const std::string &filename) override {
    (void)parser;
    (void)path;
    (void)filename;
    return Status::NOT_IMPLEMENTED;
  }

  Status GenerateRootFile(const Parser &parser,
                          const std::string &path) override {
    (void)parser;
    (void)path;
    return Status::NOT_IMPLEMENTED;
  }

  bool IsSchemaOnly() const override { return true; }

  bool SupportsBfbsGeneration() const override { return true; }

  bool SupportsRootFileGeneration() const override { return false; }

  IDLOptions::Language Language() const override { return IDLOptions::kOCaml; }

  std::string LanguageName() const override { return "OCaml"; }

  uint64_t SupportedAdvancedFeatures() const FLATBUFFERS_OVERRIDE {
    return r::AdvancedArrayFeatures | r::AdvancedUnionFeatures |
           r::OptionalScalars | r::DefaultVectorsAndStrings;
  }

 private:
  struct Node;

  const std::string RuntimeNS = "Rt";

  std::string UnionReadIdent(const r::Enum *enum_def) {
    const auto enum_name = enum_def->name()->str();
    std::string read_fn = enum_reader_idents_[enum_name];
    if (read_fn.empty()) {
      read_fn = "read_table_" + namer_.Function(namer_.Denamespace(enum_name)) +
                "__" + NumToString(ident_counter_++);
      enum_reader_idents_[enum_name] = read_fn;
    }
    return read_fn;
  }

  std::string UnionVectorReadIdent(const r::Enum *enum_def) {
    const auto enum_name = enum_def->name()->str();
    std::string read_fn = union_vector_reader_idents_[enum_name];
    if (read_fn.empty()) {
      read_fn = "read_vector_" +
                namer_.Function(namer_.Denamespace(enum_name)) + "__" +
                NumToString(ident_counter_++);
      union_vector_reader_idents_[enum_name] = read_fn;
    }
    return read_fn;
  }

  std::string StructSetIdent(const r::Object *object) {
    const auto object_name = object->name()->str();
    std::string repr = enum_reader_idents_[object_name];
    if (repr.empty()) {
      repr = "set_" + namer_.Function(namer_.Denamespace(object_name)) + "__" +
             NumToString(ident_counter_++);
      enum_reader_idents_[object_name] = repr;
    }
    return repr;
  }

  // ===== One module per schema file =====

  // Finds the schema being compiled and the files of the other definitions.
  bool SplitByFile() {
    if (!schema_->fbs_files()) {
      status_detail = ": the schema does not record its files";
      return false;
    }
    std::map<std::string, std::vector<std::string>> includes;
    std::set<std::string> included;
    for (const auto *file : *schema_->fbs_files()) {
      auto &names = includes[file->filename()->str()];
      if (!file->included_filenames()) continue;
      for (const auto *name : *file->included_filenames()) {
        names.push_back(name->str());
        if (name->str() != file->filename()->str()) {
          included.insert(name->str());
        }
      }
    }

    // OCaml modules cannot depend on each other.
    std::vector<std::string> path;
    std::set<std::string> done;
    std::function<bool(const std::string &)> visit =
        [&](const std::string &file) {
          auto at = std::find(path.begin(), path.end(), file);
          if (at != path.end()) {
            status_detail = ": circular include: ";
            for (; at != path.end(); ++at) {
              status_detail += StripPath(*at) + " -> ";
            }
            status_detail += StripPath(file);
            return false;
          }
          if (done.count(file)) return true;
          path.push_back(file);
          for (const auto &next : includes[file]) {
            // A schema including itself adds nothing.
            if (next != file && !visit(next)) return false;
          }
          path.pop_back();
          done.insert(file);
          return true;
        };
    std::map<std::string, std::string> modules;
    for (const auto &file : includes) {
      if (!visit(file.first)) return false;
    }
    // Without cycles, only the schema being compiled is not included.
    for (const auto &file : includes) {
      if (!included.count(file.first)) output_file_ = file.first;
    }

    for (const auto &file : includes) {
      const std::string module = FileModule(file.first);
      if (!IsFileModuleName(module)) {
        status_detail = ": " + StripPath(file.first) +
                        " does not give a usable module name: " + module;
        return false;
      }
      const auto added = modules.emplace(module, file.first);
      if (!added.second) {
        status_detail = ": two schemas give the module " + module + ": " +
                        added.first->second + " and " + file.first;
        return false;
      }
    }

    auto collect = [&](const std::string &name, const std::string &file) {
      if (file != output_file_) external_[name] = file;
    };
    ForAllObjects(schema_->objects(), [&](const r::Object *object) {
      collect(object->name()->str(), object->declaration_file()->str());
    });
    ForAllEnums(schema_->enums(), [&](const r::Enum *enum_def) {
      collect(enum_def->name()->str(), enum_def->declaration_file()->str());
    });

    const auto root = schema_->root_table();
    if (root && IsExternal(root->name()->str())) {
      status_detail = ": root_type " + root->name()->str() +
                      " must be declared in " + StripPath(output_file_);
      return false;
    }
    return true;
  }

  std::string OutputStem(const std::string &file) {
    const std::string name = namer_.File(StripExtension(StripPath(file)));
    return name.substr(0, name.rfind('.'));
  }

  std::string FileModule(const std::string &file) {
    std::string module = OutputStem(file);
    if (!module.empty()) {
      module[0] = static_cast<char>(
          std::toupper(static_cast<unsigned char>(module[0])));
    }
    return module;
  }

  // A name the generated code does not already use for a module.
  static bool IsFileModuleName(const std::string &name) {
    for (const char *taken :
         { "Array", "Builder", "Flatbuffers", "Int64", "List", "Mutate",
           "Option", "Rt", "Stdlib", "String", "Struct", "Union", "Vector",
           "Vector64", "Verify" }) {
      if (name == taken) return false;
    }
    if (name.empty() || !std::isalpha(static_cast<unsigned char>(name[0]))) {
      return false;
    }
    return std::all_of(name.begin(), name.end(), [](char c) {
      return std::isalnum(static_cast<unsigned char>(c)) || c == '_';
    });
  }

  static void CollectModuleNames(const Node &node,
                                 std::set<std::string> &names) {
    for (const auto &child : node.nodes) {
      names.insert(child.name);
      CollectModuleNames(child, names);
    }
  }

  // A local module of the same name would hide another file's, which is then
  // reached through an alias.
  void NameExternals() {
    std::set<std::string> local;
    CollectModuleNames(root_node_, local);
    for (const auto &definition : external_) {
      const std::string module = FileModule(definition.second);
      if (local.count(module)) aliases_[module] = "File'" + module;
    }
  }

  bool IsExternal(const std::string &full_name) const {
    return external_.count(full_name) != 0;
  }

  // The full path of another file's definition.
  std::string ExternalRef(const std::string &full_name) {
    std::string ref = FileModule(external_.at(full_name));
    const auto alias = aliases_.find(ref);
    if (alias != aliases_.end()) ref = alias->second;
    for (const auto &label : NamespaceComponents(full_name)) {
      ref += "." + namer_.Namespace(label);
    }
    return ref;
  }

  const r::Enum *External(const r::Enum *enum_def) const {
    return IsExternal(enum_def->name()->str()) ? enum_def : nullptr;
  }

  // The enum of another file that a value of this type belongs to, or null.
  // Its type is private there, so values are converted on the way in and out.
  const r::Enum *ExternalEnum(const r::Type *type, bool element_type = false) {
    const auto base = element_type ? type->element() : type->base_type();
    if (!IsScalar(base) || type->index() < 0) return nullptr;
    const auto enum_def = GetEnum(type, element_type);
    return External(enum_def);
  }

  // An expression of the underlying type, as the enum.
  std::string ToEnum(const r::Enum *enum_def, const std::string &value) {
    if (!enum_def) return value;
    return ExternalRef(enum_def->name()->str()) + ".of_underlying (" + value +
           ")";
  }

  // An expression of the enum type, as the underlying scalar.
  std::string OfEnum(const r::Enum *enum_def, const std::string &value) {
    if (!enum_def) return value;
    return "(" + value + " : " + ExternalRef(enum_def->name()->str()) +
           ".t :> " + GenerateImplNs(enum_def->underlying_type()) + ".t)";
  }

  // Get FQ names of objects/enums that an object's type definition depends on
  std::set<std::string> GetDependencies(const r::Object *object) {
    std::set<std::string> deps;
    const std::string obj_name = object->name()->str();
    ForAllFields(object, false, [&](const r::Field *field) {
      if (field->deprecated()) return;
      const r::BaseType bt = field->type()->base_type();
      if (IsScalar(bt) && field->type()->index() >= 0) {
        deps.insert(GetEnum(field->type())->name()->str());
      }
      if (bt == r::Obj) {
        auto name = GetObject(field->type())->name()->str();
        if (name != obj_name) deps.insert(name);
      }
      if ((bt == r::Vector || bt == r::Vector64)) {
        if (field->type()->element() == r::Obj) {
          auto name = GetObject(field->type(), true)->name()->str();
          if (name != obj_name) deps.insert(name);
        }
        if (IsScalar(field->type()->element()) && field->type()->index() >= 0) {
          deps.insert(GetEnum(field->type())->name()->str());
        }
        if (field->type()->element() == r::Union) {
          auto enum_def = GetEnum(field->type(), /*element_type=*/true);
          deps.insert(enum_def->name()->str());
          ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
            if (e->union_type()->base_type() == r::Obj) {
              auto name = GetObject(e->union_type())->name()->str();
              if (name != obj_name) deps.insert(name);
            }
          });
        }
      }
      if (bt == r::Union) {
        auto enum_def = GetEnum(field->type());
        deps.insert(enum_def->name()->str());
        ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
          if (e->union_type()->base_type() == r::Obj) {
            auto name = GetObject(e->union_type())->name()->str();
            if (name != obj_name) deps.insert(name);
          }
        });
      }
      if (bt == r::Array) {
        if (field->type()->element() == r::Obj) {
          auto name = GetObject(field->type(), true)->name()->str();
          if (name != obj_name) deps.insert(name);
        }
        if (IsScalar(field->type()->element()) && field->type()->index() >= 0) {
          deps.insert(GetEnum(field->type())->name()->str());
        }
      }
    });
    return deps;
  }

  void GenerateUnionReadFns(std::string &impl) {
    const auto indent = Indent(1);

    std::vector<const r::Enum *> unions;
    ForAllEnums(schema_->enums(), [&](const r::Enum *enum_def) {
      if (enum_def->is_union()) unions.push_back(enum_def);
    });

    if (unions.empty()) return;

    impl += "module Union = struct";
    for (auto enum_def : unions) {
      const std::string ns = GenerateImplNs(enum_def->underlying_type());
      const std::string reader_name = UnionReadIdent(enum_def);

      const std::string args = GenerateUnionArgs(enum_def->underlying_type());
      impl += "\n" + indent + "let " + reader_name + args +
              " b__ i__ t__ o__ =\n";
      impl += indent + "  match " + ns + ".to_default " +
              OfEnum(External(enum_def), "t__") +
              " with\n";
      ForAllEnumValues(enum_def, [&](const reflection::EnumVal *e) {
        auto arg = namer_.Variable(e->name()->str());
        impl += indent + "  | " + Int64ToString(e->value()) +
                " when Option.is_some " + arg + " -> ";
        impl += "Option.get " + arg;
        if (e->union_type()->base_type() == r::None) {
          impl += "\n";
        } else if (e->union_type()->base_type() == r::Obj &&
                   GetObject(e->union_type())->is_struct()) {
          impl += " (Rt.Struct.read_union b__ o__ i__)\n";
        } else {
          impl += " (" + GenerateImplNs(e->union_type()) +
                  ".read_table b__ o__ i__)\n";
        }
      });
      impl += indent + "  | _ -> default t__\n";

      if (IsUnionVectorEnum(enum_def)) {
        const std::string vector_reader_name = UnionVectorReadIdent(enum_def);
        impl += "\n" + indent + "let " + vector_reader_name + args +
                " b__ tags__ values__ i__ =\n";
        const auto external = External(enum_def);
        impl += indent + "  let t__ = " +
                ToEnum(external, ns + ".Vector.get b__ tags__ i__") + " in\n";
        impl += indent + "  match " + ns + ".to_default " +
                OfEnum(external, "t__") + " with\n";
        ForAllEnumValues(enum_def, [&](const reflection::EnumVal *e) {
          auto arg = namer_.Variable(e->name()->str());
          impl += indent + "  | " + Int64ToString(e->value()) +
                  " when Option.is_some " + arg + " -> ";
          impl += "Option.get " + arg;
          if (e->union_type()->base_type() == r::None) {
            impl += "\n";
          } else {
            impl += " (Rt.Ref.Vector.get b__ values__ i__)\n";
          }
        });
        impl += indent + "  | _ -> default t__\n";
      }
    }
    impl += "end\n\n";
  }

  // Union readers take one optional argument per member beside `~default`, and
  // the vector forms call each other by name inside that scope.
  std::string FindUnionMemberCollision() {
    std::string collision;
    ForAllEnums(schema_->enums(), [&](const r::Enum *enum_def) {
      if (!enum_def->is_union()) return;
      ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
        const auto member = namer_.Variable(e->name()->str());
        if (member == "default") collision = member;
      });
    });
    ForAllObjects(schema_->objects(), [&](const r::Object *object) {
      ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
        if (field->deprecated() || !IsUnionVectorField(field)) return;
        const auto fn = namer_.Function(namer_.Field(*field));
        ForAllEnumValues(
            GetEnum(field->type(), /*element_type=*/true),
            [&](const r::EnumVal *e) {
              const auto member = namer_.Variable(e->name()->str());
              if (member == fn || member == fn + "_length") collision = member;
            });
      });
    });
    return collision;
  }

  void GenerateStructSetFns(std::string &impl) {
    const auto indent = Indent(1);

    std::vector<const r::Object *> structs;
    ForAllObjects(schema_->objects(), [&](const r::Object *object) {
      if (object->is_struct()) structs.push_back(object);
    });

    if (structs.empty()) return;

    // Topologically sort structs so dependencies come first, allowing
    // simple `let` instead of `let rec ... and ...`.
    std::map<std::string, int> name_to_idx;
    for (size_t i = 0; i < structs.size(); i++)
      name_to_idx[structs[i]->name()->str()] = static_cast<int>(i);

    std::vector<int> order;
    std::vector<int> state(structs.size(), 0);  // 0=unvisited, 1=visiting, 2=done
    std::function<void(int)> visit = [&](int i) {
      if (state[i] == 2) return;
      state[i] = 1;
      ForAllFields(structs[i], false, [&](const r::Field *field) {
        const r::Object *dep = nullptr;
        if (field->type()->base_type() == r::Obj) {
          dep = GetObject(field->type());
        } else if (field->type()->base_type() == r::Array &&
                   field->type()->element() == r::Obj) {
          dep = GetObject(field->type(), true);
        }
        if (dep && dep->is_struct()) {
          auto it = name_to_idx.find(dep->name()->str());
          if (it != name_to_idx.end() && state[it->second] != 1)
            visit(it->second);
        }
      });
      state[i] = 2;
      order.push_back(i);
    };
    for (size_t i = 0; i < structs.size(); i++) visit(static_cast<int>(i));

    impl += "module Struct = struct\n";
    for (auto idx : order) {
      auto object = structs[idx];
      std::string set_args;
      std::string set_body;
      bool first_field = true;
      ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
        const auto arg_name = namer_.Variable(field->name()->str());
        set_args += (first_field ? "" : ", ") + arg_name + "_";

        if (field->type()->base_type() == r::Array) {
          auto elem_type = field->type()->element();
          uint32_t elem_size = field->type()->element_size();
          std::string set_fn;
          const std::string elem = OfEnum(ExternalEnum(field->type(), true),
                                          "v_");
          if (IsScalar(elem_type)) {
            set_fn = RuntimeNS + ".Builder.Unsafe.set_scalar T" +
                     r::EnumNameBaseType(elem_type);
          } else if (elem_type == r::Obj) {
            auto obj = GetObject(field->type(), true);
            set_fn = StructSetIdent(obj);
            elem_size = obj->bytesize();
          }
          set_body += indent + "  Array.iteri (fun j_ v_ -> " + set_fn +
                      " b (i + " + NumToString(field->offset()) +
                      " + j_ * " + NumToString(elem_size) +
                      ") " + elem + ") " + arg_name + "_;\n";
        } else {
          set_body += indent + "  " + StructSetFn(field->type()) + " b (i + " +
                      NumToString(field->offset()) + ") " +
                      OfEnum(ExternalEnum(field->type()), arg_name + "_") +
                      ";\n";
        }
        if (field->padding() != 0) {
          auto pad_offset = field->offset();
          if (field->type()->base_type() == r::Array) {
            uint32_t actual_elem_size = field->type()->element_size();
            if (field->type()->element() == r::Obj) {
              actual_elem_size = GetObject(field->type(), true)->bytesize();
            }
            pad_offset += field->type()->fixed_length() * actual_elem_size;
          } else {
            pad_offset += field->type()->base_size();
          }
          set_body +=
              indent + "  Rt.Builder.Unsafe.set_padding b (i + " +
              NumToString(pad_offset) + ") " +
              NumToString(field->padding()) + ";\n";
        }

        first_field = false;
      });

      impl += "\n" + indent + "let " + StructSetIdent(object) + " b i (" +
              set_args + ") =\n" + set_body + indent + "  ()\n";
    }
    impl += "end\n\n";
  }

  // ===== Verification =====

  std::string VerifyIdent(const std::string &kind, const std::string &name) {
    std::string ident = verify_idents_[name];
    if (ident.empty()) {
      ident = kind + "_" + namer_.Function(namer_.Denamespace(name)) + "__" +
              NumToString(verify_counter_++);
      verify_idents_[name] = ident;
    }
    return ident;
  }

  std::string TableVerifyIdent(const r::Object *object) {
    return VerifyIdent("table", object->name()->str());
  }

  std::string UnionVerifyIdent(const r::Enum *enum_def) {
    return VerifyIdent("union", enum_def->name()->str());
  }

  const r::Field *FindFieldById(const r::Object *object, int64_t id) {
    const r::Field *found = nullptr;
    ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
      if (static_cast<int64_t>(field->id()) == id) found = field;
    });
    return found;
  }

  const r::Field *FindKeyField(const r::Object *object) {
    const r::Field *found = nullptr;
    ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
      if (field->key()) found = field;
    });
    return found;
  }

  // True for the implicit discriminator field of a union or union vector; it
  // is verified together with the value field it belongs to.
  static bool IsUnionTypeField(const r::Field *field) {
    const r::BaseType bt = field->type()->base_type();
    if (bt == r::UType) return true;
    return (bt == r::Vector || bt == r::Vector64) &&
           field->type()->element() == r::UType;
  }

  static bool IsUnionVectorTypeField(const r::Field *field) {
    const r::BaseType bt = field->type()->base_type();
    return (bt == r::Vector || bt == r::Vector64) &&
           field->type()->element() == r::UType;
  }

  static bool IsUnionVectorField(const r::Field *field) {
    const r::BaseType bt = field->type()->base_type();
    return (bt == r::Vector || bt == r::Vector64) &&
           field->type()->element() == r::Union;
  }

  bool IsUnionVectorEnum(const r::Enum *enum_def) {
    bool found = false;
    ForAllObjects(schema_->objects(), [&](const r::Object *object) {
      ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
        if (IsUnionVectorField(field) &&
            GetEnum(field->type(), /*element_type=*/true) == enum_def) {
          found = true;
        }
      });
    });
    return found;
  }

  bool IsUnionStructObject(const r::Object *object) {
    bool found = false;
    ForAllEnums(schema_->enums(), [&](const r::Enum *enum_def) {
      if (!enum_def->is_union()) return;
      ForAllEnumValues(enum_def, [&](const r::EnumVal *value) {
        if (value->union_type()->base_type() == r::Obj &&
            GetObject(value->union_type()) == object) {
          found = true;
        }
      });
    });
    return found;
  }

  // Byte size of a vector element as laid out in the buffer.
  uint32_t VectorElementSize(const r::Type *type) {
    const r::BaseType elem = type->element();
    if (elem == r::Obj) {
      auto obj = GetObject(type, /*element_type=*/true);
      // Tables are referenced by a 32-bit offset, structs are inline.
      return obj->is_struct() ? obj->bytesize() : 4;
    }
    if (elem == r::String) return 4;
    return type->element_size();
  }

  std::string BoolLit(bool b) const { return b ? "true" : "false"; }

  // One field check inside a table verifier callback.
  std::string GenerateFieldVerify(const r::Object *object,
                                  const r::Field *field) {
    const r::BaseType bt = field->type()->base_type();
    const std::string name = "\"" + namer_.Field(*field) + "\"";
    const std::string voff = NumToString(field->offset());
    const std::string required = BoolLit(field->required());
    const bool vec64 = (bt == r::Vector64);
    const std::string off64 = BoolLit(field->offset64() || vec64);
    const std::string common =
        " ~name:" + name + " ~voff:" + voff + " ~required:" + required;

    if (bt == r::Union) {
      const r::Field *type_field = FindFieldById(object, field->id() - 1);
      if (!type_field) return "{{ ERROR union type field }}";
      auto enum_def = GetEnum(field->type());
      return "V.field_union v ~name:" + name +
             " ~type_voff:" + NumToString(type_field->offset()) +
             " ~voff:" + voff + " ~required:" + required + " ~tag_size:" +
             NumToString(enum_def->underlying_type()->base_size()) + " " +
             UnionVerifyIdent(enum_def);
    }

    if ((bt == r::Vector || bt == r::Vector64) &&
        field->type()->element() == r::Union) {
      const r::Field *type_field = FindFieldById(object, field->id() - 1);
      if (!type_field) return "{{ ERROR union vector type field }}";
      auto enum_def = GetEnum(field->type(), /*element_type=*/true);
      return "V.field_union_vector v ~name:" + name +
             " ~type_voff:" + NumToString(type_field->offset()) +
             " ~voff:" + voff + " ~required:" + required + " ~tag_size:" +
             NumToString(enum_def->underlying_type()->base_size()) + " " +
             UnionVerifyIdent(enum_def);
    }

    if (IsScalar(bt)) {
      const uint32_t size = field->type()->base_size();
      return "V.field_inline v" + common + " ~size:" + NumToString(size) +
             " ~align:" + NumToString(size);
    }

    if (bt == r::String) {
      return "V.field_string v" + common + " ~off64:" + off64;
    }

    if (bt == r::Obj) {
      auto obj = GetObject(field->type());
      if (obj->is_struct()) {
        return "V.field_inline v" + common +
               " ~size:" + NumToString(obj->bytesize()) +
               " ~align:" + NumToString(obj->minalign());
      }
      return "V.field_table v" + common + " ~off64:" + off64 + " " +
             TableVerifyIdent(obj);
    }

    if (bt == r::Vector || bt == r::Vector64) {
      const std::string widths =
          " ~off64:" + off64 + " ~vec64:" + BoolLit(vec64);

      if (HasFlexbuffer(field)) {
        return "V.field_flexbuffer v" + common + widths;
      }

      // A [ubyte] vector annotated nested_flatbuffer is verified both as a
      // byte vector and, recursively, as a buffer of the referenced root.
      auto nested_type = GetNestedFlatbuffer(field);
      if (!nested_type.empty()) {
        return "V.field_nested_buffer v" + common + widths + " " +
               TableVerifyIdent(
                   FindNestedRoot(nested_type, object->name()->str()));
      }

      const r::BaseType elem = field->type()->element();
      if (elem == r::String) {
        return "V.field_vector_string v" + common + widths;
      }
      if (elem == r::Obj) {
        auto obj = GetObject(field->type(), /*element_type=*/true);
        if (!obj->is_struct()) {
          return "V.field_vector_table v" + common + widths + " " +
                 TableVerifyIdent(obj);
        }
      }
      return "V.field_vector v" + common + widths +
             " ~elem_size:" + NumToString(VectorElementSize(field->type()));
    }

    // Fixed-size arrays only occur inside structs, which are verified as one
    // inline range by their containing table.
    return "{{ ERROR GenerateFieldVerify }}";
  }

  void GenerateTableVerify(const r::Object *object, const std::string &indent,
                           std::string &impl) {
    std::vector<std::string> checks;
    ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
      if (field->deprecated()) return;
      if (IsUnionTypeField(field)) return;
      checks.push_back(GenerateFieldVerify(object, field));
    });

    impl += TableVerifyIdent(object) + " v pos =\n";
    impl += indent + "  V.enter_table v pos\n";
    if (checks.empty()) {
      impl += indent + "  && V.exit_table v true\n";
      return;
    }
    impl += indent + "  && V.exit_table v\n";
    for (size_t i = 0; i < checks.size(); i++) {
      impl += indent + "       " + (i == 0 ? "(  " : "&& ") + checks[i] + "\n";
    }
    impl += indent + "       )\n";
  }

  void GenerateUnionVerify(const r::Enum *enum_def, const std::string &indent,
                           std::string &impl) {
    impl += UnionVerifyIdent(enum_def) + " v tag slot =\n";
    impl += indent + "  match tag with\n";
    ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
      const std::string variant = "\"" + namer_.Variant(e->name()->str()) + "\"";
      const r::BaseType bt = e->union_type()->base_type();
      impl += indent + "  | " + Int64ToString(e->value()) + " -> ";
      if (bt == r::None) {
        impl += "V.union_none v slot\n";
      } else if (bt == r::String) {
        impl += "V.union_string v slot ~variant:" + variant + "\n";
      } else if (bt == r::Obj) {
        auto obj = GetObject(e->union_type());
        if (obj->is_struct()) {
          impl += "V.union_struct v slot ~variant:" + variant +
                  " ~size:" + NumToString(obj->bytesize()) +
                  " ~align:" + NumToString(obj->minalign()) + "\n";
        } else {
          impl += "V.union_table v slot ~variant:" + variant + " " +
                  TableVerifyIdent(obj) + "\n";
        }
      } else {
        impl += "V.union_unknown v tag slot\n";
      }
    });
    impl += indent + "  | _ -> V.union_unknown v tag slot\n";
  }

  // Emits a hidden `module Verify` holding one callback per table and one
  // dispatcher per union. They form a single `let rec` group so recursive and
  // cross-namespace schemas need no forward declarations, and they stay out of
  // the .mli because only the root wrappers are declared there.
  void GenerateVerifyFns(std::string &impl) {
    const auto indent = Indent(1);

    std::vector<const r::Object *> tables;
    ForAllObjects(schema_->objects(), [&](const r::Object *object) {
      if (!object->is_struct()) tables.push_back(object);
    });
    std::vector<const r::Enum *> unions;
    ForAllEnums(schema_->enums(), [&](const r::Enum *enum_def) {
      if (enum_def->is_union()) unions.push_back(enum_def);
    });

    if (tables.empty() && unions.empty()) return;

    // Assign identifiers up front so callbacks can refer to each other.
    for (auto object : tables) TableVerifyIdent(object);
    for (auto enum_def : unions) UnionVerifyIdent(enum_def);

    impl += "module Verify = struct\n";
    impl += indent + "module V = Flatbuffers.Verifier\n\n";
    bool first = true;
    for (auto object : tables) {
      impl += indent + (first ? "let rec " : "and ");
      GenerateTableVerify(object, indent, impl);
      first = false;
    }
    for (auto enum_def : unions) {
      impl += indent + (first ? "let rec " : "and ");
      GenerateUnionVerify(enum_def, indent, impl);
      first = false;
    }
    impl += "end\n\n";
  }

  // Object API: inline polymorphic variant type
  void GenerateUnionObj(const r::Enum *enum_def, int level, std::string &intf,
                        std::string &impl) {
    const auto indent = Indent(level);
    const std::string enum_name = enum_def->name()->str();
    std::string union_def = indent + "type obj = [\n";
    ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
      const auto variant = ObjVariantName(e->name()->str());
      if (e->union_type()->base_type() == r::None) {
        union_def += indent + "  | `" + variant + "\n";
      } else if (e->union_type()->base_type() == r::Obj) {
        auto obj = GetObject(e->union_type());
        auto rel = NamespaceRelComponents(obj->name()->str(), enum_name);
        union_def +=
            indent + "  | `" + variant + " of " + NsRef(rel, "obj") + "\n";
      } else if (e->union_type()->base_type() == r::String) {
        union_def += indent + "  | `" + variant + " of string\n";
      }
    });
    // A tag added by a newer schema.
    union_def += indent + "  | `Unknown of int\n";
    union_def += indent + "]\n";
    intf += "\n" + union_def;
    impl += "\n" + union_def;
  }

  static bool IsBitFlags(const r::Enum *enum_def) {
    auto attrs = enum_def->attributes();
    return attrs && attrs->LookupByKey("bit_flags");
  }

  // The name of a value's constant, renamed when a helper has it.
  std::string EnumConstant(const r::Enum *enum_def, const r::EnumVal *e) {
    const std::string name = namer_.Variant(e->name()->str());
    bool taken = name == "all" || name == "of_string";
    if (IsBitFlags(enum_def)) {
      for (const char *helper :
           { "empty", "union", "mem", "to_list", "of_list" }) {
        if (name == helper) taken = true;
      }
    }
    return taken ? name + "_" : name;
  }

  // `to_default` of a `uint` sign-extends the int32 that holds it.
  std::string EnumLiteral(const r::Enum *enum_def, const r::EnumVal *e) const {
    int64_t value = e->value();
    if (enum_def->underlying_type()->base_type() == r::UInt) {
      value = static_cast<int32_t>(value);
    }
    return Int64ToString(value);
  }

  void GenerateEnumHelpers(const r::Enum *enum_def, int level,
                           std::string &intf, std::string &impl) {
    const auto indent = Indent(level);
    const std::string ns = GenerateImplNs(enum_def->underlying_type());

    intf += "\n" + indent + "(** Every value, as declared. *)\n" + indent +
            "val all : t list\n\n" + indent +
            "(** The inverse of [to_string] on [all]. *)\n" + indent +
            "val of_string : string -> t option\n";
    std::string all;
    ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
      all += (all.empty() ? " " : "; ") + EnumConstant(enum_def, e);
    });
    impl += "\n" + indent + "let all = [" + all + " ]\n";
    impl += "\n" + indent + "let of_string = function\n";
    ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
      impl += indent + "  | \"" + namer_.Variant(e->name()->str()) +
              "\" -> Some " + EnumConstant(enum_def, e) + "\n";
    });
    impl += indent + "  | _ -> None\n";

    if (!IsBitFlags(enum_def)) return;
    intf += "\n" + indent + "(** No flag set. *)\n" + indent +
            "val empty : t\n\n" + indent + "val union : t -> t -> t\n\n" +
            indent +
            "(** [mem flags x] is true when [x] has every bit of [flags]. *)\n" +
            indent + "val mem : t -> t -> bool\n\n" + indent +
            "(** The flags of [all] set in a value. *)\n" + indent +
            "val to_list : t -> t list\n\n" + indent +
            "val of_list : t list -> t\n";
    impl += "\n" + indent + "let empty = " + ns + ".of_default 0L\n";
    impl += "\n" + indent + "let union a b =\n" + indent + "  " + ns +
            ".of_default (Int64.logor (" + ns + ".to_default a) (" + ns +
            ".to_default b))\n";
    impl += "\n" + indent + "let mem flags x =\n" + indent +
            "  let bits = " + ns + ".to_default flags in\n" + indent +
            "  Int64.equal (Int64.logand (" + ns +
            ".to_default x) bits) bits\n";
    impl += "\n" + indent +
            "let to_list x = List.filter (fun flag -> mem flag x) all\n";
    impl += indent + "let of_list flags = List.fold_left union empty flags\n";
  }

  void GenerateEnum(const r::Enum *enum_def, int level, std::string &intf,
                    std::string &impl) {
    const auto indent = Indent(level);
    const std::string ns = GenerateImplNs(enum_def->underlying_type());
    const std::string type = ns + ".t";

    intf += indent + "type t = private " + type + "\n\n";
    impl += indent + "type t = " + type + "\n\n";

    // enum constants
    ForAllEnumValues(enum_def, [&](const reflection::EnumVal *e) {
      const auto comment = GenerateDocumentation(e->documentation(), level);
      if (!comment.empty()) intf += "\n" + comment;
      intf += indent + "val " + EnumConstant(enum_def, e) + " : t\n";
      impl += indent + "let " + EnumConstant(enum_def, e) + " = " + ns +
              ".of_default " + Int64ToString(e->value()) + "\n";
    });

    // of_underlying: convert from the underlying scalar type to the enum type
    intf += "\n" + indent + "val of_underlying : " + type + " -> t\n";
    impl += "\n" + indent + "let of_underlying x = x\n";

    // to_string for enums and union tags
    intf += indent + "val to_string : t -> string\n";
    impl += "\n" + indent + "let to_string e =\n";
    impl += indent + "  match " + ns + ".to_default e with\n";
    ForAllEnumValues(enum_def, [&](const reflection::EnumVal *e) {
      impl += indent + "  | " + EnumLiteral(enum_def, e) + " -> \"" +
              namer_.Variant(e->name()->str()) + "\"\n";
    });
    impl += indent + "  | x -> \"<" + enum_def->name()->str() +
            ": \" ^ (Int64.to_string x) ^ \">\"\n";

    GenerateEnumHelpers(enum_def, level, intf, impl);

    if (!enum_def->is_union()) {
      // vector module
      intf += "\n" + indent +
              "module Vector : Rt.VectorS with type 'b elt := t and type "
              "builder_elt := t\n";
      impl += "\n" + indent + "module Vector = " + ns + ".Vector\n";
      intf += indent +
              "module Vector64 : Rt.VectorS with type 'b elt := t and type "
              "builder_elt := t\n";
      impl += indent + "module Vector64 = " + ns + ".Vector64\n";
    } else {
      const std::string enum_name = enum_def->name()->str();
      if (!options_.ocaml_no_object_api) GenerateUnionObj(enum_def, level, intf, impl);
      std::string wip_def = indent + "type wip = [\n";
      ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
        const auto variant = ObjVariantName(e->name()->str());
        if (e->union_type()->base_type() == r::None) {
          wip_def += indent + "  | `" + variant + "\n";
        } else {
          wip_def += indent + "  | `" + variant + " of " +
                     GenerateUnionBuilderType(e->union_type(), enum_name) +
                     "\n";
        }
      });
      wip_def += indent + "]\n";
      intf += "\n" + wip_def;
      impl += "\n" + wip_def;
    }
  }

  // `root`, `verify` and `finish_buf` of one table. Only the schema's root
  // table has a file identifier and extension; their values are added by
  // EmitFacade, outside the recursive modules.
  void GenerateEntryPoints(const r::Object *object, int level,
                           std::string &intf, std::string &impl) {
    const std::string indent = Indent(level);
    const bool is_root = schema_->root_table() == object;
    const auto ident = is_root ? schema_->file_ident()->str() : std::string();
    const std::string identifier =
        ident.empty() ? "?identifier:None"
                      : "~identifier:" + StringLiteral(ident);

    if (is_root) {
      intf += indent + "val extension : string option\n";
      intf += indent + "val identifier : string option\n";
    }
    if (!ident.empty()) {
      intf += indent +
              "val has_identifier : ?size_prefixed:bool -> ?off:int -> "
              "'b Flatbuffers.Primitives.t -> 'b -> bool\n";
      impl += indent +
              "let has_identifier ?(size_prefixed = false) ?(off = 0) p b = " +
              RuntimeNS +
              ".get_identifier p b ~size_prefixed ~off = " +
              StringLiteral(ident) + "\n";
    }

    intf += indent +
            "val root : ?size_prefixed:bool -> ?off:int -> 'b "
            "Flatbuffers.Primitives.t "
            "-> 'b -> t " +
            RuntimeNS + ".root\n";
    impl += indent +
            "let[@inline] root ?(size_prefixed = false) ?(off = 0) p b = " +
            RuntimeNS + ".get_root p b ~size_prefixed ~off\n";

    intf += indent +
            "val root_mut : ?size_prefixed:bool -> ?off:int -> 'a "
            "Flatbuffers.Primitives.Mutable.t -> 'a -> t " +
            RuntimeNS + ".mut_root\n";
    impl += indent +
            "let[@inline] root_mut ?(size_prefixed = false) ?(off = 0) w b = " +
            RuntimeNS + ".get_mut_root w b ~size_prefixed ~off\n";

    if (!options_.ocaml_no_verifier) {
      GenerateRootVerify(object, indent, identifier, intf, impl);
    }

    intf += indent +
            "val finish_buf : ?size_prefixed:bool -> 'a "
            "Flatbuffers.Primitives.t -> Rt.Builder.t -> t Rt.wip -> 'a\n";
    // Eta-expanded, to stay polymorphic without a signature.
    impl += indent + "let finish_buf ?(size_prefixed = false) p b t = " +
            RuntimeNS +
            ".Builder.finish " + identifier + " ~size_prefixed p b t\n";

    intf += indent +
            "val finish_view : ?size_prefixed:bool -> Rt.Builder.t -> t "
            "Rt.wip -> Rt.Builder.view * int * int\n\n";
    impl += indent + "let finish_view ?(size_prefixed = false) b t = " +
            RuntimeNS + ".Builder.finish_view " + identifier +
            " ~size_prefixed b t\n\n";
  }

  void GenerateRootVerify(const r::Object *object, const std::string &indent,
                          const std::string &identifier, std::string &intf,
                          std::string &impl) {
    // Structural verification of an untrusted buffer. `root` stays unchecked
    // and unchanged; `root_verified` verifies once and then hands back the
    // very same zero-copy root.
    const std::string verifier_ns = "Flatbuffers.Verifier";
    const std::string verify_args =
        "?options:" + verifier_ns + ".options -> ?size_prefixed:bool -> "
        "?off:int -> 'b Flatbuffers.Primitives.t -> 'b -> ";
    intf += indent + "val verify : " + verify_args + "(unit, " + verifier_ns +
            ".error) result\n";
    impl += indent + "let verify ?options ?size_prefixed ?off p b =\n" +
            indent + "  " + verifier_ns +
            ".verify_root ?options ?size_prefixed ?off " + identifier +
            " p b Verify." + TableVerifyIdent(object) + "\n";
    intf += indent + "val root_verified : " + verify_args + "(t " + RuntimeNS +
            ".root, " + verifier_ns + ".error) result\n";
    impl += indent + "let root_verified ?options ?size_prefixed ?off p b =\n" +
            indent +
            "  match verify ?options ?size_prefixed ?off p b with\n" + indent +
            "  | Ok () -> Ok (root ?size_prefixed ?off p b)\n" + indent +
            "  | Error e -> Error e\n";
  }

  void GenerateObject(const r::Object *object, int level, std::string &intf,
                      std::string &impl) {
    const std::string indent = Indent(level);
    const std::string obj_name = object->name()->str();
    std::string obj_ns;
    const std::string obj_shortname = namer_.Denamespace(obj_name, obj_ns);

    if (object->is_struct()) {
      intf +=
          indent + "type t = " + StructReprArgTypes(object, obj_ns) + "\n\n";
      impl += indent + "type t = " + StructReprArgTypes(object, obj_ns, false) +
              "\n\n";
    } else {
      intf += indent + "type t\n\n";
      impl += indent + "type t\n\n";
    }

    // vector module
    if (object->is_struct()) {
      std::string struct_functor_arg =
              " (struct type nonrec t = t type builder_elt = t let size = " +
              NumToString(object->bytesize()) + " let minalign = " +
              NumToString(object->minalign()) + " let set = Struct." +
              StructSetIdent(object) + " end)";
      intf += indent +
              "module Vector : Rt.VectorS with type 'b elt := ('b, t) " +
              RuntimeNS + ".fb and type builder_elt := t\n\n";
      impl += indent + "module Vector = " + RuntimeNS +
              ".Struct.Vector" + struct_functor_arg + "\n\n";
      intf += indent +
              "module Vector64 : Rt.VectorS with type 'b elt := ('b, t) " +
              RuntimeNS + ".fb and type builder_elt := t\n\n";
      impl += indent + "module Vector64 = " + RuntimeNS +
              ".Struct.Vector64" + struct_functor_arg + "\n\n";
      // Per file, the union may be in a schema that includes this one.
      if (options_.ocaml_module_per_file || IsUnionStructObject(object)) {
        intf += indent + "val create : Rt.Builder.t -> t -> t Rt.wip\n\n";
        impl += indent +
                "let create b value = Rt.Builder.create_struct Struct." +
                StructSetIdent(object) + " ~size:" +
                NumToString(object->bytesize()) + " ~align:" +
                NumToString(object->minalign()) + " b value\n\n";
      }
    } else {
      intf += indent +
              "module Vector : Rt.VectorS with type 'b elt := ('b, t) " +
              RuntimeNS + ".fb and type builder_elt := " + "t " + RuntimeNS +
              ".wip" + "\n\n";
      const std::string elt = " (struct type nonrec t = t end)\n\n";
      impl += indent + "module Vector = " + RuntimeNS + ".Ref.Vector_of" + elt;
      intf += indent +
              "module Vector64 : Rt.VectorS with type 'b elt := ('b, t) " +
              RuntimeNS + ".fb and type builder_elt := " + "t " + RuntimeNS +
              ".wip" + "\n\n";
      impl += indent + "module Vector64 = " + RuntimeNS + ".Ref64.Vector_of" + elt;
    }

    if (!object->is_struct()) GenerateEntryPoints(object, level, intf, impl);

    // create all the field accessors.
    ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
      if (field->deprecated()) { return; }
      if (IsUnionVectorTypeField(field)) { return; }

      const auto comment = GenerateDocumentation(field->documentation(), level);
      if (!comment.empty()) intf += "\n" + comment;

      const std::string field_name = namer_.Field(*field);
      const r::BaseType field_type = field->type()->base_type();

      // fixed-length array fields (only in structs)
      if (field_type == r::Array && object->is_struct()) {
        auto fixed_len = field->type()->fixed_length();
        auto elem_type = field->type()->element();
        // element_size from reflection is the base type size, not the
        // struct bytesize. Use the object's bytesize for struct elements.
        uint32_t elem_size = field->type()->element_size();
        if (elem_type == r::Obj) {
          elem_size = GetObject(field->type(), true)->bytesize();
        }

        // length constant
        intf += indent + "val " + namer_.Function(field_name) +
                "_length : int\n";
        impl += indent + "let " + namer_.Function(field_name) +
                "_length = " + NumToString(fixed_len) + "\n";

        // element reader type for interface
        std::string elem_reader_type;
        if (IsImmediateType(field->type(), true)) {
          elem_reader_type =
              GenerateIntfNs(field->type(), obj_name, true) + ".t";
        } else {
          elem_reader_type = "('b, " +
              GenerateIntfNs(field->type(), obj_name, true) +
              ".t) " + RuntimeNS + ".fb";
        }

        // indexed accessor
        intf += indent + "val " + namer_.Function(field_name) +
                " : 'b " + RuntimeNS + ".buf -> ('b, t) " + RuntimeNS +
                ".fb -> int -> " + elem_reader_type + "\n";
        impl += indent + "let[@inline] " + namer_.Function(field_name) +
                " b s i = " +
                ToEnum(ExternalEnum(field->type(), true),
                       GenerateImplNs(field->type(), true) +
                           ".read_offset b s (" + NumToString(field->offset()) +
                           " + i * " + NumToString(elem_size) + ")") +
                "\n";
        return;
      }

      // generate accessor interface
      if (IsUnionVectorField(field)) {
        auto args = GenerateUnionArgTypes(field->type(), obj_name, true);
        const std::string fn = namer_.Function(field_name);
        const std::string receiver =
            " 'b Rt.buf -> ('b, t) " + RuntimeNS + ".fb -> ";
        intf += indent + "val " + fn + "_length : 'b Rt.buf -> ('b, t) " +
                RuntimeNS + ".fb -> int\n";
        intf += indent + "val " + fn + " :" + args + receiver +
                "int -> 'a\n";
        intf += indent + "val " + fn + "_iter :" + args + receiver +
                "('a -> unit) -> unit\n";
        intf += indent + "val " + fn + "_to_list :" + args + receiver +
                "'a list\n";
        intf += indent + "val " + fn + "_to_array :" + args + receiver +
                "'a array\n";
      } else if (field_type == r::Union) {
        auto args = GenerateUnionArgTypes(field->type(), obj_name);
        intf += indent + "val " + namer_.Function(field_name) + " :" + args +
                " 'b Rt.buf -> ('b, t) " + RuntimeNS + ".fb -> 'a\n";
      } else {
        // For DefaultVectorsAndStrings: non-optional, non-required reference
        // fields are read as optional since the default isn't in the buffer.
        bool reader_opt = field->optional() && !object->is_struct();
        if (!object->is_struct() && !field->optional() && !field->required() &&
            !IsImmediateType(field->type())) {
          reader_opt = true;
        }
        intf += indent + "val " + namer_.Function(field_name) +
                " : 'b Rt.buf -> ('b, t) " + RuntimeNS + ".fb -> " +
                GenerateReaderType(
                    field->type(), obj_name, reader_opt) +
                "\n";
      }

      // generate accessor implementation
      if (object->is_struct()) {
        impl += indent + "let[@inline] " + namer_.Function(field_name) +
                " b s = " +
                ToEnum(ExternalEnum(field->type()),
                       GenerateImplNs(field->type()) + ".read_offset b s " +
                           NumToString(field->offset())) +
                "\n";
      } else {
        if (IsUnionVectorField(field)) {
          const r::Field *type_field = FindFieldById(object, field->id() - 1);
          auto enum_def = GetEnum(field->type(), /*element_type=*/true);
          const std::string fn = namer_.Function(field_name);
          const std::string args = GenerateUnionArgs(field->type(), true);
          const std::string call_args = args + " b__ o__";
          impl += indent + "let[@inline] " + fn + "_length b__ o__ =\n";
          if (field->required()) {
            impl += indent + "  Rt.Ref.Vector.length b__ (Rt.Ref.read_table b__ o__ " +
                    NumToString(type_field->offset()) + ")\n";
          } else {
            impl += indent + "  Rt.Option.fold ~none:0";
            impl += " ~some:(Rt.Ref.Vector.length b__)";
            impl += " (Rt.Ref.read_table_opt b__ o__ " +
                    NumToString(type_field->offset()) + ")\n";
          }
          impl += indent + "let[@inline] " + fn + args + " b__ o__ i__ =\n";
          impl += indent + "  Union." + UnionVectorReadIdent(enum_def) + args +
                  " b__ (Rt.Ref.read_table b__ o__ " +
                  NumToString(type_field->offset()) +
                  ") (Rt.Ref.read_table b__ o__ " + NumToString(field->offset()) +
                  ") i__\n";
          impl += indent + "let " + fn + "_iter" + args + " b__ o__ f__ =\n";
          impl += indent + "  for i__ = 0 to " + fn + "_length b__ o__ - 1 do\n";
          impl += indent + "    f__ (" + fn + call_args + " i__)\n";
          impl += indent + "  done\n";
          impl += indent + "let " + fn + "_to_list" + args + " b__ o__ =\n";
          impl += indent + "  List.init (" + fn + "_length b__ o__) (" + fn +
                  call_args + ")\n";
          impl += indent + "let " + fn + "_to_array" + args + " b__ o__ =\n";
          impl += indent + "  Array.init (" + fn + "_length b__ o__) (" + fn +
                  call_args + ")\n";
        } else if (field_type == r::Union) {
          auto ns = GenerateIntfNs(field->type(), obj_name);
          auto args = GenerateUnionArgs(field->type());
          // When the tag vtable slot is absent, read_table_default returns 0
          // (None). The union reader's match handles this: if ~none is provided
          // it fires; otherwise the catch-all ~default receives the None tag.
          impl += indent + "let[@inline] " + namer_.Function(field_name) +
                  args + " b__ o__ = Union." +
                  UnionReadIdent(GetEnum(field->type())) + " b__ " +
                  NumToString(field->offset()) + " (" + field_name +
                  UnionTypeFieldSuffix() + " b__ o__)" + args + " o__\n";
        } else {
          std::string getter_fn, default_arg;
          bool is_offset64 = field->offset64();
          if (field->optional()) {
            getter_fn = ".read_table_opt";
          } else if (field->required()) {
            getter_fn = ".read_table";
          } else if (!IsImmediateType(field->type())) {
            // DefaultVectorsAndStrings: string/vector/object fields with
            // defaults are read as optional at the zero-copy level since
            // the default value is not stored in the buffer.
            getter_fn = ".read_table_opt";
          } else {
            getter_fn = ".(read_table_default";
            default_arg = " ~default:(" + GenerateDefault(field) + "))";
          }
          std::string read =
              GenerateImplNs(field->type(), false, is_offset64) + getter_fn +
              " b o " + NumToString(field->offset()) + default_arg;
          const auto external = ExternalEnum(field->type());
          if (external && field->optional()) {
            read = "Stdlib.Option.map " +
                   ExternalRef(external->name()->str()) + ".of_underlying (" +
                   read + ")";
          } else {
            read = ToEnum(external, read);
          }
          impl += indent + "let[@inline] " + namer_.Function(field_name) +
                  " b o = " + read + "\n";
        }
      }

      // A string neither optional nor required has a default.
      if (field_type == r::String && !object->is_struct() &&
          !field->optional() && !field->required()) {
        const std::string fn = namer_.Function(field_name);
        intf += "\n" + indent + "(** [" + fn +
                "], or the schema's default when absent. *)\n" + indent +
                "val " + fn + "_or_default : 'b " + RuntimeNS +
                ".buf -> ('b, t) " + RuntimeNS + ".fb -> string\n\n";
        impl += indent + "let[@inline] " + fn + "_or_default b__ o__ =\n" +
                indent + "  " + RuntimeNS + ".Option.fold ~none:" +
                StringDefault(field) + " ~some:(fun v__ -> " + RuntimeNS +
                ".String.to_string b__ v__) (" + fn + " b__ o__)\n";
      }

      // generate nested flatbuffer accessor if applicable
      if (!object->is_struct()) {
        auto nested_type = GetNestedFlatbuffer(field);
        if (!nested_type.empty()) {
          const auto nested_obj = FindNestedRoot(nested_type, obj_name);
          std::string nested_ns;
          const auto nested_name = namer_.Function(
              namer_.Denamespace(nested_obj->name()->str(), nested_ns));
          auto rel = NamespaceRelComponents(
              nested_obj->name()->str(), obj_name);
          // If empty (self-referential), use just "t"; otherwise qualify
          std::string type_ref;
          if (rel.empty()) {
            type_ref = "t";
          } else {
            type_ref = ModuleRef(rel) + ".t";
          }

          // interface: returns a root of the nested type
          intf += indent + "val " + namer_.Function(field_name) +
                  "_as_" + nested_name +
                  " : 'b Rt.buf -> ('b, t) " + RuntimeNS + ".fb -> " +
                  type_ref + " " + RuntimeNS + ".root option\n";

          // implementation: read vector, extract as nested root
          impl += indent + "let[@inline] " + namer_.Function(field_name) +
                  "_as_" + nested_name +
                  " b o = " + RuntimeNS + ".Option.fold" +
                  " ~none:None" +
                  " ~some:(fun v -> Some (" + RuntimeNS +
                  (field_type == r::Vector64 ? ".get_nested_root64"
                                             : ".get_nested_root") +
                  " b v))" +
                  " (" + namer_.Function(field_name) + " b o)\n";
        }

        if (HasFlexbuffer(field)) {
          const std::string fn = namer_.Function(field_name);
          intf += indent + "val " + fn +
                  "_flexbuffer_root : 'b Rt.buf -> ('b, t) " + RuntimeNS +
                  ".fb -> Flatbuffers.Flexbuffers.t option\n";
          impl += indent + "let[@inline] " + fn +
                  "_flexbuffer_root b o = " + RuntimeNS + ".Option.fold" +
                  " ~none:None" +
                  " ~some:(fun v -> Some (" + RuntimeNS +
                  ".get_flexbuffer_root b v))" +
                  " (" + fn + " b o)\n";
        }
      }
    });

    // generate lookup_by_key if object has a key field
    {
      const r::Field *key_field = FindKeyField(object);

      if (key_field) {
        const std::string key_name = namer_.Field(*key_field);
        const r::BaseType key_type = key_field->type()->base_type();
        const bool is_string_key = (key_type == r::String);

        // Determine key type for interface
        std::string key_type_str;
        if (is_string_key) {
          key_type_str = "string";
        } else {
          key_type_str = GenerateType(key_field->type(), obj_name);
        }

        // interface
        intf += indent + "val lookup_by_key : 'b " + RuntimeNS +
                ".buf -> ('b, Vector.t) " + RuntimeNS + ".fb -> " +
                key_type_str + " -> ('b, t) " + RuntimeNS + ".fbopt\n";

        // implementation
        std::string cmp_expr;
        if (is_string_key) {
          cmp_expr = "String.compare (" + RuntimeNS +
                     ".String.to_string buf (" + namer_.Function(key_name) +
                     " buf elt)) key";
        } else {
          const auto external = ExternalEnum(key_field->type());
          cmp_expr = "Flatbuffers.Primitives.compare_scalar " +
                     ScalarTypeConstructor(key_field->type()) + " " +
                     OfEnum(external,
                            "(" + namer_.Function(key_name) + " buf elt)") +
                     " " + OfEnum(external, "key");
        }

        if (object->is_struct()) {
          impl += indent + "let[@inline] lookup_by_key buf vec_off key = " +
                  RuntimeNS + ".lookup_by_key_struct ~size:" +
                  NumToString(object->bytesize()) + " ~minalign:" +
                  NumToString(object->minalign()) + " " +
                  "buf vec_off " +
                  "(fun elt -> " + cmp_expr + ")\n";
        } else {
          impl += indent + "let[@inline] lookup_by_key buf vec_off key = " +
                  RuntimeNS + ".lookup_by_key_ref buf vec_off " +
                  "(fun elt -> " + cmp_expr + ")\n";
        }

        const std::string builder_elt =
            object->is_struct() ? "t" : "t " + RuntimeNS + ".wip";
        intf += indent + "val create_sorted_vector : Rt.Builder.t -> " +
                builder_elt + " array -> Vector.t Rt.wip\n";
        if (object->is_struct()) {
          std::string left_pattern = "(";
          std::string right_pattern = "(";
          std::string left_key;
          std::string right_key;
          bool first = true;
          ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
            const std::string arg = namer_.Variable(field->name()->str());
            if (!first) {
              left_pattern += ", ";
              right_pattern += ", ";
            }
            if (field == key_field) {
              left_pattern += arg + "_left";
              right_pattern += arg + "_right";
              left_key = arg + "_left";
              right_key = arg + "_right";
            } else {
              left_pattern += "_";
              right_pattern += "_";
            }
            first = false;
          });
          left_pattern += ")";
          right_pattern += ")";
          impl += indent + "let create_sorted_vector b values =\n";
          impl += indent + "  let sorted = Array.copy values in\n";
          left_key = OfEnum(ExternalEnum(key_field->type()), left_key);
          right_key = OfEnum(ExternalEnum(key_field->type()), right_key);
          impl += indent + "  Array.sort (fun " + left_pattern + " " +
                  right_pattern + " -> Flatbuffers.Primitives.compare_scalar " +
                  ScalarTypeConstructor(key_field->type()) + " " + left_key +
                  " " + right_key + ") sorted;\n";
          impl += indent + "  Vector.create b sorted\n";
        } else {
          impl += indent + "let create_sorted_vector b values =\n";
          impl += indent + "  Rt.Builder.create_sorted_vector_ref b";
          if (is_string_key) {
            impl += " ~compare:(Rt.Builder.compare_table_string_key ~voff:" +
                    NumToString(key_field->offset()) + " b) values\n";
          } else {
            impl += " ~compare:(Rt.Builder.compare_table_scalar_key " +
                    ScalarTypeConstructor(key_field->type()) + " ~voff:" +
                    NumToString(key_field->offset()) + " ~default:(" +
                    GenerateImplNs(key_field->type()) + "." +
                    GenerateDefault(key_field) + ") b) values\n";
          }
        }
      }
    }

    if (!object->is_struct()) {
      // generate builder
      const std::string indent2 = Indent(level + 1);

      impl += "\n" + indent + "module Builder = struct\n";
      impl += indent2 + "type t = Rt.Builder.t\n\n";

      intf += "\n" + indent + "module Builder : sig\n";
      intf += indent2 + "type t\n\n";

      impl += indent2 + "let start b = Rt.Builder.start_table b ~n_fields:" +
              NumToString(object->fields()->size()) + "\n";
      std::string require;
      ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
        if (field->deprecated() || !field->required()) return;
        if (IsUnionTypeField(field)) return;
        require += Indent(level + 2) + "Rt.Builder.require_slot b " +
                   NumToString(field->id()) + " \"" + obj_name + "." +
                   field->name()->str() + "\";\n";
      });
      if (require.empty()) {
        impl += indent2 + "let finish b = Rt.Builder.end_table b\n";
      } else {
        impl += indent2 + "let finish b =\n" + require + Indent(level + 2) +
                "Rt.Builder.end_table b\n";
      }

      intf += indent2 + "val start : Rt.Builder.t -> t\n";
      intf += indent2 + "val finish : t -> " + ModuleRef(NamespaceRelComponents(obj_name, obj_ns)) +
              ".t Rt.wip\n";

      ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
        // Skip writing deprecated fields altogether.
        if (field->deprecated()) { return; }

        const std::string field_name = namer_.Field(*field);
        const r::BaseType field_type = field->type()->base_type();

        if (IsUnionVectorTypeField(field)) {
          return;
        } else if (IsUnionVectorField(field)) {
          auto enum_def = GetEnum(field->type(), /*element_type=*/true);
          const std::string fn = namer_.Function(field_name);
          const std::string union_ns =
              GenerateIntfNs(field->type(), obj_ns, /*element_type=*/true);
          const std::string prepared_type = fn + "_prepared";
          const std::string tag_constructor =
              "Flatbuffers.Primitives.TUByte";

          intf += indent2 + "type " + prepared_type + "\n";
          intf += indent2 + "val create_" + fn + " : Rt.Builder.t -> " +
                  union_ns + ".wip array -> " + prepared_type + "\n";
          intf += indent2 + "val add_" + fn + " : " + prepared_type +
                  " -> t -> t\n";

          impl += indent2 + "type " + prepared_type +
                  " = unit Rt.wip * unit Rt.wip\n";
          impl += indent2 + "let create_" + fn + " b values =\n";
          impl += indent2 + "  let tags = Array.map (function\n";
          ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
            const auto variant = ObjVariantName(e->name()->str());
            impl += indent2 + "    | `" + variant;
            if (e->union_type()->base_type() != r::None) impl += " _";
            impl += " -> " +
                    OfEnum(External(enum_def),
                           union_ns + "." + EnumConstant(enum_def, e)) +
                    "\n";
          });
          impl += indent2 + "  ) values in\n";
          impl += indent2 + "  let offsets = Array.map (function\n";
          ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
            const auto variant = ObjVariantName(e->name()->str());
            impl += indent2 + "    | `" + variant;
            if (e->union_type()->base_type() == r::None) {
              impl += " -> None\n";
            } else {
              impl += " offset -> Some (Rt.Builder.erase offset)\n";
            }
          });
          impl += indent2 + "  ) values in\n";
          impl += indent2 + "  Rt.Builder.create_union_vector " +
                  tag_constructor + " b tags offsets\n";
          impl += indent2 + "let add_" + fn + " (tags, values) t =\n";
          impl += indent2 + "  let t = Rt.Ref.push_slot " +
                  NumToString(field->id() - 1) + " tags t in\n";
          impl += indent2 + "  Rt.Ref.push_slot " +
                  NumToString(field->id()) + " values t\n";
        } else if (field_type == r::UType) {
          return;  // no builder function for tags
        } else if (field_type == r::Union) {
          ForAllEnumValues(GetEnum(field->type()), [&](const r::EnumVal *e) {
            if (e->union_type()->base_type() == r::None) return;
            const auto variant_name = namer_.Variant(e->name()->str());
            // Eta-expanded: a partial application would not generalize.
            impl += indent2 + "let add_" + namer_.Function(field_name) + "_" +
                    variant_name + " v__ t__ = Rt.Ref.push_union " +
                    NumToString(field->id() - 1) + " " +
                    NumToString(field->id()) + " " +
                    OfEnum(External(GetEnum(field->type())),
                           GenerateIntfNs(field->type(), obj_ns) + "." +
                               EnumConstant(GetEnum(field->type()), e)) +
                    " v__ t__\n";
            intf += indent2 + "val add_" + namer_.Function(field_name) + "_" +
                    variant_name + " : " +
                    GenerateUnionBuilderType(e->union_type(), obj_ns) +
                    " -> t -> t\n";
          });
        } else {
          // struct fields take an extra arg
          std::string push_fn, repr_arg, default_arg;
          bool is_offset64 = field->offset64();
          if (IsStruct(field->type())) {
            auto object = GetObject(field->type());
            repr_arg = " Struct." + StructSetIdent(object) + " " +
                       NumToString(object->bytesize()) + " " +
                       NumToString(object->minalign());
          }
          if (!field->optional() && !field->required() &&
              IsImmediateType(field->type())) {
            push_fn = ".(push_slot_default";
            default_arg = " ~default:(" + GenerateDefault(field) + "))";
          } else {
            push_fn = ".push_slot";
          }
          // References are eta-expanded, to stay polymorphic.
          const bool is_ref =
              !IsImmediateType(field->type()) && !IsStruct(field->type());
          const auto external = ExternalEnum(field->type());
          const std::string params = is_ref || external ? " v__ t__" : "";
          const std::string args =
              external ? " " + OfEnum(external, "v__") + " t__" : params;
          impl += indent2 + "let add_" + namer_.Function(field_name) + params +
                  " = " +
                  GenerateImplNs(field->type(), false, is_offset64) + push_fn +
                  repr_arg + " " + NumToString(field->id()) + default_arg + args +
                  "\n";
          intf += indent2 + "val add_" + namer_.Function(field_name) + " : " +
                  GenerateBuilderType(field->type(), obj_ns) + " -> t -> t\n";
        }
      });
      impl += indent + "end\n";
      intf += indent + "end\n";

      GenerateCreate(object, level, intf, impl);
    }

    if (!options_.ocaml_no_object_api) {
      GenerateObjectApi(object, level, intf, impl);
    }

    // Last, so that the module's name shadows nothing generated above.
    GenerateMutators(object, level, intf, impl);
  }

  // In-place writes of the scalars stored in a table or struct. Union tags and
  // keys are left out: changing one breaks typing or lookup.
  void GenerateMutators(const r::Object *object, int level, std::string &intf,
                        std::string &impl) {
    const std::string indent = Indent(level);
    const std::string body = Indent(level + 1);
    const std::string obj_name = object->name()->str();
    const bool is_struct = object->is_struct();
    std::string sigs, fns;
    ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
      if (field->deprecated() || field->key()) return;
      const auto type = field->type();
      const bool is_array = is_struct && type->base_type() == r::Array;
      const auto base = is_array ? type->element() : type->base_type();
      if (!IsScalar(base) || base == r::UType) return;
      const std::string name = namer_.Function(namer_.Field(*field));
      const std::string value =
          GenerateIntfNs(type, obj_name, is_array) + ".t";
      const std::string ty =
          "Flatbuffers.Primitives.T" + std::string(r::EnumNameBaseType(base));
      const std::string offset = NumToString(field->offset());
      sigs += body + "val " + name + " : 'b " + RuntimeNS +
              ".mut -> ('b, t) " + RuntimeNS + ".fb -> " +
              (is_array ? "int -> " : "") + value + " -> " +
              (is_struct ? "unit" : "bool") + "\n";
      if (is_array) {
        fns += body + "let " + name + " m o i v =\n" + body +
               "  if i < 0 || i >= " + NumToString(type->fixed_length()) +
               " then Stdlib.invalid_arg \"index out of bounds\";\n" + body +
               "  " + RuntimeNS + ".set_struct_field " + ty + " m o (" + offset +
               " + i * " + NumToString(type->element_size()) + ") " +
               OfEnum(ExternalEnum(type, true), "v") + "\n";
      } else {
        fns += body + "let[@inline] " + name + " m o v = " + RuntimeNS +
               (is_struct ? ".set_struct_field " : ".set_table_field ") + ty +
               " m o " + offset + " " + OfEnum(ExternalEnum(type), "v") + "\n";
      }
    });
    if (sigs.empty()) return;
    const std::string doc =
        is_struct
            ? "(** Overwrite a field in place. *)\n"
            : "(** Overwrite a field in place, or return [false] if the table "
              "does not\n" +
                  indent + "    store it. *)\n";
    intf += "\n" + indent + doc + indent + "module Mutate : sig\n" + sigs +
            indent + "end\n";
    impl += "\n" + indent + "module Mutate = struct\n" + fns + indent + "end\n";
  }

  // A whole table in one call, over the `Builder` functions. Arguments are
  // added in field order, as `pack` does.
  void GenerateCreate(const r::Object *object, int level, std::string &intf,
                      std::string &impl) {
    const std::string indent = Indent(level);
    const std::string body = Indent(level + 1);
    std::string obj_ns;
    namer_.Denamespace(object->name()->str(), obj_ns);
    std::string types, params, adds;
    ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
      if (field->deprecated() || IsUnionTypeField(field)) return;
      const std::string name = namer_.Field(*field);
      const std::string fn = namer_.Function(name);
      const r::BaseType bt = field->type()->base_type();
      const bool required = field->required();
      const bool has_default = IsScalar(bt) && !field->optional();

      std::string type;
      if (IsUnionVectorField(field)) {
        type = "Builder." + fn + "_prepared";
      } else if (bt == r::Union) {
        type = GenerateIntfNs(field->type(), obj_ns) + ".wip";
      } else {
        type = GenerateBuilderType(field->type(), obj_ns);
      }
      types += (required ? "" : "?") + name + ":" + type + " -> ";

      if (has_default) {
        std::string value = GenerateDefault(field);
        // Qualified: an earlier argument may be called `nan` or `infinity`.
        for (const char *special : { "nan", "infinity", "neg_infinity" }) {
          if (value == std::string("of_default ") + special) {
            value = std::string("of_default Stdlib.") + special;
          }
        }
        params += " ?(" + name + " = " +
                  ToEnum(ExternalEnum(field->type()),
                         GenerateImplNs(field->type()) + "." + value) +
                  ")";
      } else {
        params += (required ? " ~" : " ?") + name;
      }

      const bool given = has_default || required;
      const std::string value = given ? name : "v__";
      std::string add;
      if (bt == r::Union) {
        add = "(match " + value + " with\n";
        ForAllEnumValues(GetEnum(field->type()), [&](const r::EnumVal *e) {
          const auto variant = ObjVariantName(e->name()->str());
          if (e->union_type()->base_type() == r::None) {
            add += body + "  | `" + variant + " -> t__\n";
          } else {
            add += body + "  | `" + variant + " v__ -> Builder.add_" + fn +
                   "_" + namer_.Variant(e->name()->str()) + " v__ t__\n";
          }
        });
        add += body + "  )";
      } else {
        add = "Builder.add_" + fn + " " + value + " t__";
      }
      adds += body + "let t__ = ";
      if (!given) adds += "match " + name + " with None -> t__ | Some v__ -> ";
      adds += add + " in\n";
    });

    intf += "\n" + indent + "val create : " + types + "Rt.Builder.t -> t " +
            RuntimeNS + ".wip\n";
    impl += "\n" + indent + "let create" + params + " b__ =\n" + body +
            "let t__ = Builder.start b__ in\n" + adds + body +
            "Builder.finish t__\n";
  }

  // The member a required union defaults to, or null when none has a default.
  const r::EnumVal *DefaultMember(const r::Enum *enum_def,
                                  std::set<const r::Object *> &visiting) {
    const r::EnumVal *found = nullptr;
    ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
      const r::BaseType bt = e->union_type()->base_type();
      if (found || bt == r::None) return;
      if (bt != r::Obj ||
          HasDefaultObj(GetObject(e->union_type()), visiting)) {
        found = e;
      }
    });
    return found;
  }

  // False when required fields form a cycle: no finite object exists.
  bool HasDefaultObj(const r::Object *object,
                     std::set<const r::Object *> &visiting) {
    if (object->is_struct()) return true;
    if (!visiting.insert(object).second) return false;
    bool result = true;
    ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
      if (field->deprecated() || !field->required()) return;
      const r::BaseType bt = field->type()->base_type();
      if (bt == r::Obj &&
          !HasDefaultObj(GetObject(field->type()), visiting)) {
        result = false;
      }
      if (bt == r::Union && !DefaultMember(GetEnum(field->type()), visiting)) {
        result = false;
      }
    });
    visiting.erase(object);
    return result;
  }

  // The value of a field that is absent from a buffer, in the object API.
  std::string DefaultObjValue(const r::Field *field, const std::string &in_ns,
                              bool is_struct) {
    const r::BaseType bt = field->type()->base_type();
    auto child = [&](const r::Object *object) {
      return NsRef(NamespaceRelComponents(object->name()->str(), in_ns),
                   "default_obj") +
             " ()";
    };
    if (bt == r::Array) {
      const r::BaseType elem = field->type()->element();
      std::string value;
      if (elem == r::Obj) {
        value = child(GetObject(field->type(), true));
      } else {
        value = ToEnum(ExternalEnum(field->type(), true),
                       GenerateImplNs(field->type(), true) + ".of_default " +
                           (IsBool(elem)            ? "false"
                            : IsFloatingPoint(elem) ? "0.0"
                                                    : "0L"));
      }
      return "Array.init " + NumToString(field->type()->fixed_length()) +
             " (fun _ -> " + value + ")";
    }
    const bool absent = !is_struct && field->optional();
    if (IsScalar(bt)) {
      if (absent) return "None";
      return ToEnum(ExternalEnum(field->type()),
                    GenerateImplNs(field->type()) + "." +
                        GenerateDefault(field));
    }
    if (bt == r::String) return absent ? "None" : StringDefault(field);
    if (bt == r::Obj) {
      if (!is_struct && !field->required()) return "None";
      return child(GetObject(field->type()));
    }
    if (bt == r::Vector || bt == r::Vector64) {
      return IsByteString(field->type()) ? "\"\"" : "[||]";
    }
    if (bt == r::Union) {
      if (!field->required()) return "`" + ObjVariantName("NONE");
      std::set<const r::Object *> visiting;
      const r::EnumVal *e = DefaultMember(GetEnum(field->type()), visiting);
      const std::string value = e->union_type()->base_type() == r::Obj
                                    ? "(" + child(GetObject(e->union_type())) +
                                          ")"
                                    : "\"\"";
      return "`" + ObjVariantName(e->name()->str()) + " " + value;
    }
    return "{{ ERROR DefaultObjValue }}";
  }

  void GenerateDefaultObj(const r::Object *object, int level, std::string &intf,
                          std::string &impl) {
    std::set<const r::Object *> visiting;
    if (!HasDefaultObj(object, visiting)) return;
    const std::string indent = Indent(level);
    const std::string obj_name = object->name()->str();
    std::string fields;
    ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
      if (field->deprecated() || IsUnionTypeField(field)) return;
      fields += indent + "  " + namer_.Field(*field) + " = " +
                DefaultObjValue(field, obj_name, object->is_struct()) + ";\n";
    });
    // A function, so that the recursive modules hold functions only and each
    // caller gets its own arrays.
    intf += indent + "val default_obj : unit -> obj\n";
    impl += indent + "let default_obj () : obj = " +
            (fields.empty() ? "()\n" : "{\n" + fields + indent + "}\n");
  }

  void GenerateObjectApi(const r::Object *object, int level, std::string &intf,
                         std::string &impl) {
    const std::string indent = Indent(level);
    const std::string obj_name = object->name()->str();
    {
      // Count non-deprecated fields, excluding implicit union discriminators.
      int n_obj_fields = 0;
      ForAllFields(object, false, [&](const r::Field *field) {
        if (!field->deprecated() && !IsUnionTypeField(field))
          n_obj_fields++;
      });

      // Define type obj inline
      if (n_obj_fields == 0) {
        impl += "\n" + indent + "type obj = unit\n\n";
        intf += "\n" + indent + "type obj = unit\n\n";
      } else {
        std::string obj_def = indent + "type obj = {\n";
        ForAllFields(object, false, [&](const r::Field *field) {
          if (field->deprecated()) return;
          if (IsUnionTypeField(field)) return;
          std::string fname = namer_.Field(*field);
          std::string ftype = ObjFieldType(field, obj_name, object->is_struct());
          obj_def += indent + "  " + fname + " : " + ftype + ";\n";
        });
        obj_def += indent + "}\n\n";
        impl += "\n" + obj_def;
        intf += "\n" + obj_def;
      }

      GenerateDefaultObj(object, level, intf, impl);

      if (n_obj_fields == 0) {
        if (object->is_struct()) {
          intf += indent + "val unpack : 'b Rt.buf -> ('b, t) Rt.fb -> obj\n";
          impl += indent + "let unpack _b _s = ()\n";
          intf += indent + "val pack : obj -> t\n";
          impl += indent + "let pack () = ()\n";
        } else {
          intf += indent +
                  "val unpack : 'b Rt.buf -> ('b, t) Rt.fb -> obj\n";
          impl += indent + "let unpack _b _o = ()\n";
          intf += indent +
                  "val pack : Rt.Builder.t -> obj -> t Rt.wip\n";
          impl += indent +
                  "let pack b () =\n";
          impl += indent + "  let t = Builder.start b in\n";
          impl += indent + "  Builder.finish t\n";
        }

      } else {
        bool can_gen_fns = CanGenerateObjFns(object);
        bool self_ref = HasSelfReference(object);

        if (can_gen_fns && object->is_struct()) {
          // Struct unpack
          intf +=
              indent + "val unpack : 'b Rt.buf -> ('b, t) Rt.fb -> obj\n";
          impl += indent + "let unpack b__ s__ : obj = {\n";
          ForAllFields(object, false, [&](const r::Field *field) {
            if (field->deprecated()) return;
            const std::string fname = namer_.Field(*field);
            const r::BaseType bt = field->type()->base_type();
            std::string expr;

            if (bt == r::Array) {
              auto elem = field->type()->element();
              if (IsScalar(elem)) {
                expr = "Array.init " + fname + "_length (fun i -> " + fname +
                       " b__ s__ i)";
              } else if (elem == r::Obj) {
                auto obj = GetObject(field->type(), true);
                auto rel =
                    NamespaceRelComponents(obj->name()->str(), obj_name);
                expr = "Array.init " + fname + "_length (fun i -> " +
                       NsRef(rel, "unpack") + " b__ (" + fname +
                       " b__ s__ i))";
              }
            } else if (IsScalar(bt)) {
              expr = fname + " b__ s__";
            } else if (bt == r::Obj) {
              auto rel = NamespaceRelComponents(
                  GetObject(field->type())->name()->str(), obj_name);
              expr = NsRef(rel, "unpack") + " b__ (" + fname + " b__ s__)";
            }

            impl +=
                indent + "  " + fname + " = " + expr + ";\n";
          });
          impl += indent + "}\n\n";

          // Struct pack
          intf += indent + "val pack : obj -> t\n";
          int field_count = 0;
          ForAllFields(object, false, [&](const r::Field *field) {
            if (!field->deprecated()) field_count++;
          });

          impl += indent + "let pack (obj : obj) = ";
          if (field_count > 1) impl += "(";
          bool first = true;
          ForAllFields(object, false, [&](const r::Field *field) {
            if (field->deprecated()) return;
            const std::string fname = namer_.Field(*field);
            const r::BaseType bt = field->type()->base_type();
            std::string expr;

            if (bt == r::Array) {
              auto elem = field->type()->element();
              if (IsScalar(elem)) {
                expr = "obj." + fname;
              } else if (elem == r::Obj) {
                auto obj = GetObject(field->type(), true);
                auto rel =
                    NamespaceRelComponents(obj->name()->str(), obj_name);
                expr = "Array.map " + NsRef(rel, "pack") + " obj." +
                       fname;
              }
            } else if (IsScalar(bt)) {
              expr = "obj." + fname;
            } else if (bt == r::Obj) {
              auto rel = NamespaceRelComponents(
                  GetObject(field->type())->name()->str(), obj_name);
              expr = NsRef(rel, "pack") + " obj." + fname;
            }

            if (!first) impl += ", ";
            impl += expr;
            first = false;
          });
          if (field_count > 1) impl += ")";
          impl += "\n";
  
        } else if (can_gen_fns && !object->is_struct()) {
          // Table unpack
          intf +=
              indent + "val unpack : 'b Rt.buf -> ('b, t) Rt.fb -> obj\n";
          std::string rec_kw = self_ref ? "rec " : "";
          impl += indent + "let " + rec_kw + "unpack b__ o__ : obj = {\n";
          ForAllFields(object, false, [&](const r::Field *field) {
            if (field->deprecated()) return;
            if (IsUnionTypeField(field)) return;
            const std::string fname = namer_.Field(*field);
            std::string expr = TableUnpackExpr(field, obj_name);
            impl +=
                indent + "  " + fname + " = " + expr + ";\n";
          });
          impl += indent + "}\n\n";

          // Table pack
          intf += indent +
                  "val pack : Rt.Builder.t -> obj -> t Rt.wip\n";
          std::string pack_rec = self_ref ? "rec " : "";
          // If unpack used 'rec', pack needs 'and' instead of 'let rec'
          if (self_ref) {
            impl += indent + "and pack b__ (obj : obj) =\n";
          } else {
            impl += indent + "let pack b__ (obj : obj) =\n";
          }

          // Prepare phase: create offsets
          ForAllFields(object, false, [&](const r::Field *field) {
            if (field->deprecated()) return;
            if (IsUnionTypeField(field)) return;
            TablePackPrepare(field, obj_name, level, impl);
          });

          // Build phase
          impl += indent + "  let t = Builder.start b__ in\n";
          ForAllFields(object, false, [&](const r::Field *field) {
            if (field->deprecated()) return;
            if (IsUnionTypeField(field)) return;
            TablePackAdd(field, obj_name, level, impl);
          });
          impl += indent + "  Builder.finish t\n";
  
        }
        // else: skip unpack/pack (forward reference issue)
      }
    }
  }

  // ===== Object API helpers =====

  // Format a namespace-relative reference with a member suffix.
  // When rel is empty (self-reference), returns just the member name.
  std::string NsRef(const std::vector<std::string> &rel,
                     const std::string &member) {
    if (rel.empty()) return member;
    return ModuleRef(rel) + "." + member;
  }

  std::string ObjVariantName(const std::string &name) {
    std::string result = namer_.Namespace(name);
    if (result == "None") result = "None_";
    return result;
  }

  bool HasSelfReference(const r::Object *object) {
    bool self_ref = false;
    const std::string obj_name = object->name()->str();
    ForAllFields(object, false, [&](const r::Field *field) {
      if (field->deprecated()) return;
      const r::BaseType bt = field->type()->base_type();
      if (bt == r::Obj) {
        if (GetObject(field->type())->name()->str() == obj_name) self_ref = true;
      }
      if ((bt == r::Vector || bt == r::Vector64) &&
          field->type()->element() == r::Obj) {
        if (GetObject(field->type(), true)->name()->str() == obj_name)
          self_ref = true;
      }
      if ((bt == r::Vector || bt == r::Vector64) &&
          field->type()->element() == r::Union) {
        ForAllEnumValues(GetEnum(field->type(), /*element_type=*/true),
                         [&](const r::EnumVal *e) {
          if (e->union_type()->base_type() == r::Obj &&
              GetObject(e->union_type())->name()->str() == obj_name)
            self_ref = true;
        });
      }
      if (bt == r::Union) {
        ForAllEnumValues(GetEnum(field->type()), [&](const r::EnumVal *e) {
          if (e->union_type()->base_type() == r::Obj &&
              GetObject(e->union_type())->name()->str() == obj_name)
            self_ref = true;
        });
      }
    });
    return self_ref;
  }

  bool CanGenerateObjFns(const r::Object *) {
    return true;  // Dependencies are emitted first, or in the same group
  }

  // A plain [ubyte] vector, which the object API holds as a string.
  static bool IsByteString(const r::Type *type) {
    return (type->base_type() == r::Vector ||
            type->base_type() == r::Vector64) &&
           type->element() == r::UByte && type->index() < 0;
  }

  // OCaml type for a field in an obj record
  std::string ObjFieldType(const r::Field *field, const std::string &in_ns,
                            bool is_struct) {
    const r::BaseType bt = field->type()->base_type();

    // Fixed-length array
    if (bt == r::Array) {
      auto elem = field->type()->element();
      std::string et;
      if (IsScalar(elem)) {
        if (field->type()->index() >= 0)
          et = GenerateIntfNs(field->type(), in_ns, true) + ".t";
        else
          et = RuntimeNS + "." + r::EnumNameBaseType(elem) + ".t";
      } else if (elem == r::Obj) {
        auto obj = GetObject(field->type(), true);
        auto rel = NamespaceRelComponents(obj->name()->str(), in_ns);
        et = NsRef(rel, "obj");
      }
      return et + " array";
    }

    // Scalar (plain or enum)
    if (IsScalar(bt)) {
      std::string t;
      if (field->type()->index() >= 0)
        t = GenerateIntfNs(field->type(), in_ns) + ".t";
      else
        t = RuntimeNS + "." + r::EnumNameBaseType(bt) + ".t";
      if (!is_struct && field->optional()) t += " option";
      return t;
    }

    // String
    if (bt == r::String) {
      std::string t = "string";
      if (!is_struct && field->optional()) t += " option";
      return t;
    }

    // Object ref
    if (bt == r::Obj) {
      auto object = GetObject(field->type());
      auto rel = NamespaceRelComponents(object->name()->str(), in_ns);
      std::string t = NsRef(rel, "obj");
      if (!is_struct && !field->required()) t += " option";
      return t;
    }

    // Vector
    if (bt == r::Vector || bt == r::Vector64) {
      auto elem = field->type()->element();
      std::string et;
      if (elem == r::Union) {
        auto enum_def = GetEnum(field->type(), /*element_type=*/true);
        auto rel = NamespaceRelComponents(enum_def->name()->str(), in_ns);
        et = NsRef(rel, "obj");
      } else if (elem == r::String) {
        et = "string";
      } else if (IsByteString(field->type())) {
        return "string";
      } else if (IsScalar(elem)) {
        if (field->type()->index() >= 0)
          et = GenerateIntfNs(field->type(), in_ns, true) + ".t";
        else
          et = RuntimeNS + "." + r::EnumNameBaseType(elem) + ".t";
      } else if (elem == r::Obj) {
        auto obj = GetObject(field->type(), true);
        auto rel = NamespaceRelComponents(obj->name()->str(), in_ns);
        et = NsRef(rel, "obj");
      }
      return et + " array";
    }

    // Union
    if (bt == r::Union) {
      auto enum_def = GetEnum(field->type());
      auto rel = NamespaceRelComponents(enum_def->name()->str(), in_ns);
      return NsRef(rel, "obj");
    }

    return "{{ ERROR ObjFieldType }}";
  }

  // Generate table field unpack expression
  std::string TableUnpackExpr(const r::Field *field,
                               const std::string &in_ns) {
    const r::BaseType bt = field->type()->base_type();
    const std::string fname = namer_.Field(*field);

    // Scalar
    if (IsScalar(bt)) {
      return fname + " b__ o__";
    }

    // String
    if (bt == r::String) {
      if (field->optional()) {
        return RuntimeNS + ".Option.fold ~none:None ~some:(fun s -> Some (" +
               RuntimeNS + ".String.to_string b__ s)) (" + fname + " b__ o__)";
      } else if (field->required()) {
        return RuntimeNS + ".String.to_string b__ (" + fname + " b__ o__)";
      } else {
        // DefaultVectorsAndStrings: absent reads as the default
        return RuntimeNS + ".Option.fold ~none:" + StringDefault(field) +
               " ~some:(fun s -> " +
               RuntimeNS + ".String.to_string b__ s) (" + fname + " b__ o__)";
      }
    }

    // Object ref (table or struct)
    if (bt == r::Obj) {
      auto object = GetObject(field->type());
      auto rel = NamespaceRelComponents(object->name()->str(), in_ns);
      std::string unpack_fn = NsRef(rel, "unpack");
      if (field->required()) {
        return unpack_fn + " b__ (" + fname + " b__ o__)";
      } else {
        return RuntimeNS + ".Option.fold ~none:None ~some:(fun x -> Some (" +
               unpack_fn + " b__ x)) (" + fname + " b__ o__)";
      }
    }

    // Vector
    if (bt == r::Vector || bt == r::Vector64) {
      auto elem = field->type()->element();
      std::string vec_ns = GenerateIntfNs(field->type(), in_ns);

      std::string body;
      if (elem == r::Union) {
        auto enum_def = GetEnum(field->type(), /*element_type=*/true);
        body = "Array.init (" + fname + "_length b__ o__) (fun i -> " +
               fname;
        ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
          const auto variant = ObjVariantName(e->name()->str());
          if (e->union_type()->base_type() == r::None) {
            body += " ~none:`" + variant;
          } else if (e->union_type()->base_type() == r::Obj) {
            auto obj = GetObject(e->union_type());
            auto rel = NamespaceRelComponents(obj->name()->str(), in_ns);
            body += " ~" + namer_.Variable(e->name()->str()) +
                    ":(fun x -> `" + variant + " (" + NsRef(rel, "unpack") +
                    " b__ x))";
          } else if (e->union_type()->base_type() == r::String) {
            body += " ~" + namer_.Variable(e->name()->str()) +
                    ":(fun x -> `" + variant + " (" + RuntimeNS +
                    ".String.to_string b__ x))";
          }
        });
        body += UnknownTagDefault(enum_def) + " b__ o__ i)";
      } else if (elem == r::String) {
        body = "Array.map (fun s -> " + RuntimeNS +
               ".String.to_string b__ s) (" + vec_ns + ".to_array b__ v)";
      } else if (IsScalar(elem)) {
        body = vec_ns +
               (IsByteString(field->type()) ? ".to_string" : ".to_array") +
               " b__ v";
      } else if (elem == r::Obj) {
        auto obj = GetObject(field->type(), true);
        auto rel = NamespaceRelComponents(obj->name()->str(), in_ns);
        std::string uf = NsRef(rel, "unpack");
        body = "Array.map (fun x -> " + uf + " b__ x) (" + vec_ns +
               ".to_array b__ v)";
      }

      if (elem == r::Union) {
        return body;
      } else if (field->required()) {
        return "(let v = " + fname + " b__ o__ in " + body + ")";
      } else {
        const std::string none =
            IsByteString(field->type()) ? "\"\"" : "[||]";
        return RuntimeNS + ".Option.fold ~none:" + none + " ~some:(fun v -> " +
               body + ") (" + fname + " b__ o__)";
      }
    }

    // Union
    if (bt == r::Union) {
      auto enum_def = GetEnum(field->type());

      std::string expr = fname;
      ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
        const auto variant = ObjVariantName(e->name()->str());
        if (e->union_type()->base_type() == r::None) {
          expr += " ~none:`" + variant;
        } else if (e->union_type()->base_type() == r::Obj) {
          auto obj = GetObject(e->union_type());
          auto rel = NamespaceRelComponents(obj->name()->str(), in_ns);
          std::string uf = NsRef(rel, "unpack");
          expr += " ~" + namer_.Variable(e->name()->str()) +
                  ":(fun x -> `" + variant + " (" + uf +
                  " b__ x))";
        } else if (e->union_type()->base_type() == r::String) {
          expr += " ~" + namer_.Variable(e->name()->str()) +
                  ":(fun x -> `" + variant + " (" +
                  RuntimeNS + ".String.to_string b__ x))";
        }
      });
      expr += UnknownTagDefault(enum_def) + " b__ o__";
      return expr;
    }

    return "{{ ERROR TableUnpackExpr }}";
  }

  std::string UnknownTagDefault(const r::Enum *enum_def) {
    return " ~default:(fun t__ -> `Unknown (Int64.to_int (" +
           GenerateImplNs(enum_def->underlying_type()) + ".to_default " +
           OfEnum(External(enum_def), "t__") +
           ")))";
  }

  // The payload of an unknown member cannot be copied without its schema.
  std::string PackUnknownTag(const r::Enum *enum_def) {
    return "`Unknown tag__ -> invalid_arg (\"" + enum_def->name()->str() +
           ": cannot pack unknown union tag \" ^ string_of_int tag__)\n";
  }

  // Generate table pack prepare (offset creation before Builder.start)
  void TablePackPrepare(const r::Field *field, const std::string &in_ns,
                         int level, std::string &impl) {
    const r::BaseType bt = field->type()->base_type();
    const std::string fname = namer_.Field(*field);
    const std::string ind = Indent(level + 1);

    // Scalars/enums: no offset needed
    if (IsScalar(bt)) return;

    // Struct in table: inline, no offset needed
    if (bt == r::Obj && GetObject(field->type())->is_struct()) return;

    // String
    if (bt == r::String) {
      if (field->optional()) {
        impl += ind + "let " + fname + "' = Option.map (fun s -> " +
                RuntimeNS + ".String.create b__ s) obj." + fname + " in\n";
      } else if (!field->required()) {
        // Absent reads as the default.
        impl += ind + "let " + fname + "' = if obj." + fname + " = " +
                StringDefault(field) + " then None else Some (" + RuntimeNS +
                ".String.create b__ obj." + fname + ") in\n";
      } else {
        impl += ind + "let " + fname + "' = " + RuntimeNS +
                ".String.create b__ obj." + fname + " in\n";
      }
      return;
    }

    // Table ref
    if (bt == r::Obj) {
      auto object = GetObject(field->type());
      auto rel = NamespaceRelComponents(object->name()->str(), in_ns);
      std::string pf = NsRef(rel, "pack");
      if (field->required()) {
        impl += ind + "let " + fname + "' = " + pf + " b__ obj." + fname +
                " in\n";
      } else {
        impl += ind + "let " + fname + "' = Option.map (fun x -> " + pf +
                " b__ x) obj." + fname + " in\n";
      }
      return;
    }

    // Vector
    if (bt == r::Vector || bt == r::Vector64) {
      auto elem = field->type()->element();
      bool is_v64 = (bt == r::Vector64);
      std::string vs = is_v64 ? "64" : "";

      // As in C++, an empty vector is omitted unless the field is required.
      std::string some, end_some;
      if (!field->required()) {
        some = IsByteString(field->type())
                   ? "if obj." + fname + " = \"\" then None else Some ("
                   : "if Array.length obj." + fname + " = 0 then None else Some (";
        end_some = ")";
      }

      if (elem == r::Union) {
        auto enum_def = GetEnum(field->type(), /*element_type=*/true);
        impl += ind + "let " + fname + "' = " + some + "Builder.create_" + fname +
                " b__ (Array.map (function\n";
        ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
          const auto variant = ObjVariantName(e->name()->str());
          impl += ind + "  | `" + variant;
          if (e->union_type()->base_type() == r::None) {
            impl += " -> `" + variant + "\n";
          } else if (e->union_type()->base_type() == r::Obj) {
            auto obj = GetObject(e->union_type());
            auto rel = NamespaceRelComponents(obj->name()->str(), in_ns);
            if (obj->is_struct()) {
              impl += " x -> `" + variant + " (" + NsRef(rel, "create") +
                      " b__ (" + NsRef(rel, "pack") + " x))\n";
            } else {
              impl += " x -> `" + variant + " (" + NsRef(rel, "pack") +
                      " b__ x)\n";
            }
          } else if (e->union_type()->base_type() == r::String) {
            impl += " x -> `" + variant + " (" + RuntimeNS +
                    ".String.create b__ x)\n";
          }
        });
        impl += ind + "  | " + PackUnknownTag(enum_def);
        impl += ind + ") obj." + fname + ")" + end_some + " in\n";
      } else if (elem == r::String) {
        impl += ind + "let " + fname + "' = " + some + RuntimeNS +
                ".String.Vector.create b__ (Array.map (fun s -> " + RuntimeNS +
                ".String.create b__ s) obj." + fname + ")" + end_some +
                " in\n";
      } else if (IsScalar(elem)) {
        std::string sns;
        if (field->type()->index() >= 0)
          sns = GenerateIntfNs(field->type(), in_ns, true);
        else
          sns = RuntimeNS + "." + r::EnumNameBaseType(elem);
        const std::string create =
            IsByteString(field->type()) ? ".create_of_string" : ".create";
        impl += ind + "let " + fname + "' = " + some + sns + ".Vector" + vs +
                create + " b__ obj." + fname + end_some + " in\n";
      } else if (elem == r::Obj) {
        auto obj = GetObject(field->type(), true);
        auto rel = NamespaceRelComponents(obj->name()->str(), in_ns);
        std::string pack_fn = NsRef(rel, "pack");
        std::string vec_mod = NsRef(rel, "Vector" + vs);
        const bool sorted = !is_v64 && FindKeyField(obj) != nullptr;
        const std::string create_fn =
            sorted ? NsRef(rel, "create_sorted_vector") : vec_mod + ".create";
        if (obj->is_struct() && !sorted) {
          impl += ind + "let " + fname + "' = " + some + create_fn +
                  "_init b__ (Array.length obj." + fname + ") (fun i -> " +
                  pack_fn + " obj." + fname + ".(i))" + end_some + " in\n";
        } else if (obj->is_struct()) {
          impl += ind + "let " + fname + "' = " + some + create_fn +
                  " b__ (Array.map " + pack_fn + " obj." + fname + ")" +
                  end_some + " in\n";
        } else {
          impl += ind + "let " + fname + "' = " + some + create_fn +
                  " b__ (Array.map (fun x -> " + pack_fn + " b__ x) obj." +
                  fname + ")" + end_some + " in\n";
        }
      }
      return;
    }

    // Union
    if (bt == r::Union) {
      auto enum_def = GetEnum(field->type());

      impl += ind + "let " + fname + "' = match obj." + fname + " with\n";
      ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
        const auto variant = ObjVariantName(e->name()->str());
        if (e->union_type()->base_type() == r::None) {
          impl += ind + "  | `" + variant + " -> None\n";
        } else if (e->union_type()->base_type() == r::Obj) {
          auto obj = GetObject(e->union_type());
          auto rel = NamespaceRelComponents(obj->name()->str(), in_ns);
          std::string pf = NsRef(rel, "pack");
          if (obj->is_struct()) {
            impl += ind + "  | `" + variant + " x -> Some (`" + variant +
                    " (" + NsRef(rel, "create") + " b__ (" + pf +
                    " x)))\n";
          } else {
            impl += ind + "  | `" + variant +
                    " x -> Some (`" + variant + " (" + pf + " b__ x))\n";
          }
        } else if (e->union_type()->base_type() == r::String) {
          impl += ind + "  | `" + variant +
                  " x -> Some (`" + variant + " (" + RuntimeNS +
                  ".String.create b__ x))\n";
        }
      });
      impl += ind + "  | " + PackUnknownTag(enum_def);
      impl += ind + "in\n";
      return;
    }
  }

  // Generate table pack add (after Builder.start)
  void TablePackAdd(const r::Field *field, const std::string &in_ns,
                     int level, std::string &impl) {
    const r::BaseType bt = field->type()->base_type();
    const std::string fname = namer_.Field(*field);
    const std::string ind = Indent(level + 1);

    // Scalar (non-optional)
    if (IsScalar(bt) && !field->optional()) {
      impl += ind + "let t = Builder.add_" + fname + " obj." + fname +
              " t in\n";
      return;
    }

    // Optional scalar
    if (IsScalar(bt) && field->optional()) {
      impl += ind + "let t = match obj." + fname +
              " with None -> t | Some v -> Builder.add_" + fname +
              " v t in\n";
      return;
    }

    // Struct in table (inline)
    if (bt == r::Obj && GetObject(field->type())->is_struct()) {
      auto object = GetObject(field->type());
      auto rel = NamespaceRelComponents(object->name()->str(), in_ns);
      std::string pf = NsRef(rel, "pack");
      if (field->required()) {
        impl += ind + "let t = Builder.add_" + fname + " (" + pf +
                " obj." + fname + ") t in\n";
      } else {
        impl += ind + "let t = match obj." + fname +
                " with None -> t | Some s -> Builder.add_" + fname +
                " (" + pf + " s) t in\n";
      }
      return;
    }

    // String (prepared offset)
    if (bt == r::String) {
      if (!field->required()) {
        impl += ind + "let t = match " + fname +
                "' with None -> t | Some off -> Builder.add_" + fname +
                " off t in\n";
      } else {
        impl += ind + "let t = Builder.add_" + fname + " " + fname +
                "' t in\n";
      }
      return;
    }

    // Table ref (prepared offset)
    if (bt == r::Obj) {
      if (field->required()) {
        impl += ind + "let t = Builder.add_" + fname + " " + fname +
                "' t in\n";
      } else {
        impl += ind + "let t = match " + fname +
                "' with None -> t | Some off -> Builder.add_" + fname +
                " off t in\n";
      }
      return;
    }

    // Vector (prepared offset)
    if (bt == r::Vector || bt == r::Vector64) {
      if (field->required()) {
        impl += ind + "let t = Builder.add_" + fname + " " + fname +
                "' t in\n";
      } else {
        impl += ind + "let t = match " + fname +
                "' with None -> t | Some off -> Builder.add_" + fname +
                " off t in\n";
      }
      return;
    }

    // Union (prepared match)
    if (bt == r::Union) {
      auto enum_def = GetEnum(field->type());
      impl += ind + "let t = match " + fname + "' with\n";
      impl += ind + "  | None -> t\n";
      ForAllEnumValues(enum_def, [&](const r::EnumVal *e) {
        if (e->union_type()->base_type() == r::None) return;
        const auto variant = ObjVariantName(e->name()->str());
        const auto variant_fn = namer_.Variable(e->name()->str());
        impl += ind + "  | Some (`" + variant +
                " off) -> Builder.add_" + fname + "_" + variant_fn +
                " off t\n";
      });
      impl += ind + "in\n";
      return;
    }
  }

  // ===== End Object API helpers =====

  std::string Int64ToString(int64_t x) const {
    if (x < 0)
      return "(" + NumToString(x) + "L)";
    else
      return NumToString(x) + "L";
  }

  // The shortest literal that reads back as x, always a float in OCaml.
  std::string FloatToString(double x) const {
    if (x != x)
      return "nan";
    else if (x == std::numeric_limits<double>::infinity())
      return "infinity";
    else if (x == -std::numeric_limits<double>::infinity())
      return "neg_infinity";

    char buf[32];
    for (int precision = 1; precision <= 17; ++precision) {
      snprintf(buf, sizeof(buf), "%.*g", precision, x);
      if (strtod(buf, nullptr) == x) break;
    }
    std::string literal = buf;
    if (literal.find_first_of(".e") == std::string::npos) literal += ".0";
    if (literal[0] == '-') return "(" + literal + ")";
    return literal;
  }

  std::string GenerateDefault(const r::Field *field) const {
    const r::BaseType base_type = field->type()->base_type();
    const std::string f = "of_default ";
    if (IsBool(base_type))
      return f + (field->default_integer() ? "true" : "false");
    else if (IsInteger(base_type))
      return f + Int64ToString(field->default_integer());
    else if (IsFloatingPoint(base_type)) {
      double value = field->default_real();
      // Widen from binary32 so it equals the value read from a buffer.
      if (base_type == r::Float) value = static_cast<float>(value);
      return f + FloatToString(value);
    }
    else
      // should be unreachable
      return "{{ ERROR GenerateDefault }}";
  }

  std::string ScalarTypeConstructor(const r::Type *type) const {
    return "Flatbuffers.Primitives.T" +
           std::string(r::EnumNameBaseType(type->base_type()));
  }

  // A string field's default as an OCaml literal. The parser patch records
  // non-empty ones in an attribute, as the binary schema has no place for them.
  static std::string StringDefault(const r::Field *field) {
    auto attrs = field->attributes();
    auto kv = attrs ? attrs->LookupByKey("ocaml_string_default") : nullptr;
    return StringLiteral(kv && kv->value() ? kv->value()->str() : "");
  }

  // Get the nested_flatbuffer attribute value from a field, or empty string
  std::string GetNestedFlatbuffer(const r::Field *field) {
    auto attrs = field->attributes();
    if (!attrs) return "";
    auto kv = attrs->LookupByKey("nested_flatbuffer");
    if (!kv || !kv->value()) return "";
    return kv->value()->str();
  }

  bool HasFlexbuffer(const r::Field *field) {
    auto attrs = field->attributes();
    return attrs && attrs->LookupByKey("flexbuffer");
  }

  // Resolve a nested_flatbuffer name as the parser does: from the declaring
  // namespace outwards.
  const r::Object *FindNestedRoot(const std::string &name,
                                  const std::string &in_ns) {
    auto scope = NamespaceComponents(in_ns);
    while (!scope.empty()) {
      scope.pop_back();
      std::string candidate;
      for (const auto &component : scope) candidate += component + ".";
      candidate += name;
      auto object = schema_->objects()->LookupByKey(candidate.c_str());
      if (object) return object;
    }
    return nullptr;
  }

  std::string FindBadNestedRoot() {
    std::string bad;
    ForAllObjects(schema_->objects(), [&](const r::Object *object) {
      ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
        const auto name = GetNestedFlatbuffer(field);
        if (field->deprecated() || name.empty()) return;
        const auto root = FindNestedRoot(name, object->name()->str());
        if (!root || root->is_struct()) {
          bad = object->name()->str() + "." + field->name()->str() + ": " + name;
        }
      });
    });
    return bad;
  }

  // these are NOT represented by an offset (RT.fb, RT.fbopt) in the runtime:
  // scalars, enums (incl union tags)
  bool IsImmediateType(const r::Type *type, bool element_type = false) {
    const r::BaseType base_type =
        element_type ? type->element() : type->base_type();
    return IsScalar(base_type);
  }

  // in_ns should be an object/enum name as-is
  std::string GenerateIntfNs(const r::Type *type, const std::string &in_ns,
                             bool element_type = false) {
    const r::BaseType base_type =
        element_type ? type->element() : type->base_type();
    if ((IsScalar(base_type) && type->index() < 0) || base_type == r::String) {
      return RuntimeNS + "." + r::EnumNameBaseType(base_type);
    } else if (base_type == r::Vector || base_type == r::Vector64) {
      auto ns = GenerateIntfNs(type, in_ns, /*elt_type=*/true);
      if (!ns.empty()) ns += ".";
      return ns + (base_type == r::Vector64 ? "Vector64" : "Vector");
    } else if (base_type == r::Obj) {
      auto object = GetObject(type, element_type);
      return ModuleRef(
          NamespaceRelComponents(object->name()->str(), in_ns));
    } else if (base_type == r::Union || IsInteger(base_type)) {
      auto enum_def = GetEnum(type, element_type);
      return ModuleRef(
          NamespaceRelComponents(enum_def->name()->str(), in_ns));
    } else {
      return "{{ ERROR GenerateIntfNs }}\n";
    }
  }

  // namespace of reader implementations: Rt.Ref, Rt.Ref64, Rt.Struct, or Rt.Scalar
  std::string GenerateImplNs(const r::Type *type, bool element_type = false,
                              bool offset64 = false) {
    const r::BaseType base_type =
        element_type ? type->element() : type->base_type();
    if (IsScalar(base_type)) {
      return RuntimeNS + "." + r::EnumNameBaseType(base_type);
    } else if (base_type == r::Vector || base_type == r::Vector64 ||
               base_type == r::String) {
      return RuntimeNS + ((offset64 || base_type == r::Vector64) ? ".Ref64" : ".Ref");
    } else if (base_type == r::Obj) {
      auto object = GetObject(type, element_type);
      if (object->is_struct())
        return RuntimeNS + ".Struct";
      else
        return RuntimeNS + (offset64 ? ".Ref64" : ".Ref");
    } else if (base_type == r::Union) {
      const auto enum_def = GetEnum(type);
      return GenerateImplNs(enum_def->underlying_type());
    } else {
      return "{{ ERROR GenerateImplNs }}\n";
    }
  }

  std::string GenerateType(const r::Type *type, const std::string &in_ns,
                           bool intf = true) {
    auto ns = intf ? GenerateIntfNs(type, in_ns) : GenerateImplNs(type);
    if (!ns.empty()) ns += ".";
    return ns + "t";
  }

  std::string GenerateReaderType(const r::Type *type, const std::string &in_ns,
                                 bool optional = false) {
    auto type_name = GenerateType(type, in_ns);
    if (IsImmediateType(type))
      return type_name + (optional ? " option" : "");
    else
      return "('b, " + type_name + ") " + RuntimeNS +
             (optional ? ".fbopt" : ".fb");
  }

  // types for builder arguments. Just uses tuple arguments for struct types,
  // just like the Struct.Vector definition does for builder_elt ....
  std::string GenerateBuilderType(const r::Type *type,
                                  const std::string &in_ns) {
    auto type_name = GenerateType(type, in_ns);
    if (IsImmediateType(type) || IsStruct(type))
      return type_name;
    else
      return type_name + " " + RuntimeNS + ".wip";
  }

  // Union payloads are always referenced by an offset, including structs,
  // which are inline only when used as ordinary table fields or vectors.
  std::string GenerateUnionBuilderType(const r::Type *type,
                                       const std::string &in_ns) {
    auto type_name = GenerateType(type, in_ns);
    if (type->base_type() == r::None) return type_name;
    return type_name + " " + RuntimeNS + ".wip";
  }

  // need 3 forms:
  // - unexpanded, MyStruct.t (implmented with GenerateType?); for builder args
  // - 1 level: if top level type it's a struct, expanded to tuple; for mli
  // definition
  // - full: expand structs recursively, enums replaced with underlying type;
  // for ml definition
  std::string StructReprArgTypes(const r::Object *object,
                                 const std::string &in_ns, bool intf = true) {
    bool first = true;
    std::string res = "(";
    ForAllFields(object, /*reverse=*/false, [&](const r::Field *field) {
      if (field->type()->base_type() == r::Array) {
        auto elem_type = field->type()->element();
        std::string elem_repr;
        const auto external = ExternalEnum(field->type(), true);
        if (!intf && external) {
          elem_repr = ExternalRef(external->name()->str()) + ".t";
        } else if (IsScalar(elem_type)) {
          auto ns = intf ? GenerateIntfNs(field->type(), in_ns, true)
                         : GenerateImplNs(field->type(), true);
          elem_repr = ns + ".t";
        } else if (elem_type == r::Obj) {
          auto obj = GetObject(field->type(), true);
          if (intf || IsExternal(obj->name()->str())) {
            elem_repr = GenerateIntfNs(field->type(), in_ns, true) + ".t";
          } else {
            elem_repr = StructReprArgTypes(obj, in_ns, false);
          }
        }
        res += (first ? "" : " * ") + elem_repr + " array";
      } else if (!intf && ExternalEnum(field->type())) {
        res += (first ? "" : " * ") +
               ExternalRef(ExternalEnum(field->type())->name()->str()) + ".t";
      } else if (!intf && IsStruct(field->type()) &&
                 IsExternal(GetObject(field->type())->name()->str())) {
        res += (first ? "" : " * ") +
               ExternalRef(GetObject(field->type())->name()->str()) + ".t";
      } else if (IsScalar(field->type()->base_type()) ||
          (IsStruct(field->type()) && intf)) {
        res += (first ? "" : " * ") + GenerateType(field->type(), in_ns, intf);
      } else if (IsStruct(field->type()) && !intf) {
        res += (first ? "" : " * ") +
               StructReprArgTypes(GetObject(field->type()), in_ns, intf);
      } else {
        res += "{{ ERROR StructReprArgTypes }}\n";
      }
      first = false;
    });
    return res + ")";
  }

  std::string StructSetFn(const r::Type *type) {
    const r::BaseType base_type = type->base_type();
    if (IsScalar(base_type)) {
      return RuntimeNS + ".Builder.Unsafe.set_scalar T" +
             r::EnumNameBaseType(base_type);
    } else if (base_type == r::Obj) {
      auto object = GetObject(type);
      if (object->is_struct()) return StructSetIdent(object);
    }
    return "{{ ERROR StructReprArg }}";
  }

  std::string GenerateUnionArgTypes(const r::Type *type,
                                    const std::string &in_ns,
                                    bool element_type = false) {
    std::string args = "";
    ForAllEnumValues(GetEnum(type, element_type), [&](const reflection::EnumVal *e) {
      if (e->union_type()->base_type() == r::None) {
        args += " ?none:'a ->";
      } else {
        args += " ?" + namer_.Variable(e->name()->str()) + ":(" +
                GenerateReaderType(e->union_type(), in_ns) + " -> 'a) ->";
      }
    });
    const std::string tag_type =
        element_type ? GenerateIntfNs(type, in_ns, true) + ".t"
                     : GenerateType(type, in_ns);
    args += " default:(" + tag_type + " -> 'a) ->";
    return args;
  }

  // Keep the reflected enum value name: explicit schema aliases stay concise,
  // while unaliased qualified names remain collision-free when two union
  // members share the same short object name.
  std::string GenerateUnionArgs(const r::Type *type,
                                bool element_type = false) {
    std::string args = "";
    ForAllEnumValues(GetEnum(type, element_type), [&](const r::EnumVal *e) {
      args += " ?" + namer_.Variable(e->name()->str());
    });
    args += " ~default";
    return args;
  }

  std::string GenerateDocumentation(
      const flatbuffers::Vector<flatbuffers::Offset<flatbuffers::String>> *docs,
      int level, std::string extra = "") const {
    const std::string indent = Indent(level);
    std::string res = "";
    if (!docs) return res;

    std::string body_indent = indent + "    ";
    std::string text;
    flatbuffers::ForAllDocumentation(
        docs, [&](const flatbuffers::String *str) {
          if (!text.empty()) text += body_indent;
          text += str->str() + "\n";
        });
    res += indent + "(** " + CommentText(text);
    if (!extra.empty())
      res += "\n" + body_indent + CommentText(extra) + "\n";
    res += indent + "*)\n";
    return res;
  }

  std::string Indent(int level, int spaces = 2) const {
    return std::string(spaces * level, ' ');
  }

  struct Node {
    std::string source_name;
    std::string name;
    int level = 0;
    const r::Enum *enum_def = nullptr;
    const r::Object *object = nullptr;
    std::vector<Node> nodes;
  };

  std::vector<std::string> NamespaceComponents(const std::string &full_name) {
    std::vector<std::string> labels;
    size_t begin = 0;
    while (begin < full_name.size()) {
      const size_t end = full_name.find('.', begin);
      labels.push_back(full_name.substr(begin, end - begin));
      if (end == std::string::npos) break;
      begin = end + 1;
    }
    return labels;
  }

  // A definition's module in the implementation. No schema name has a quote.
  std::string FlatName(const std::string &full_name) {
    std::string name;
    for (const auto &label : NamespaceComponents(full_name)) {
      name += namer_.Namespace(label) + "'";
    }
    return name;
  }

  std::string ModuleRef(const std::vector<std::string> &rel) {
    // Flat names and other files' paths are already complete.
    if (!rel.empty() && (!current_.empty() ||
                         rel.front().find('.') != std::string::npos)) {
      return rel.front();
    }
    return namer_.Namespace(rel);
  }

  // While emitting the implementation of `current_`, a reference is the flat
  // module name, and is recorded as a dependency.
  std::vector<std::string> NamespaceRelComponents(const std::string &full_name,
                                                  const std::string &ns) {
    if (IsExternal(full_name)) return { ExternalRef(full_name) };
    if (!current_.empty()) {
      if (full_name == current_ && ns == current_) return {};
      if (full_name != current_) refs_.insert(full_name);
      return { FlatName(full_name) };
    }

    std::vector<std::string> name_components = NamespaceComponents(full_name);
    if (full_name == def_ && ns == def_) return {};
    // The definition's signature sees its ancestors and their siblings, but
    // not its own children except by its full name.
    const std::vector<std::string> scope = NamespaceComponents(def_);
    size_t common = 0;
    while (common + 1 < name_components.size() && common + 1 < scope.size() &&
           name_components[common] == scope[common]) {
      ++common;
    }

    return std::vector<std::string>(name_components.begin() + common,
                                    name_components.end());
  }

  Node *AddNode(const std::string &full_name) {
    const auto labels = NamespaceComponents(full_name);
    Node *current = &root_node_;
    int level = 0;
    for (const auto &label : labels) {
      auto child = std::find_if(
          current->nodes.begin(), current->nodes.end(),
          [&](const Node &node) { return node.source_name == label; });
      if (child == current->nodes.end()) {
        Node node;
        node.source_name = label;
        node.name = namer_.Namespace(label);
        node.level = level;
        current->nodes.push_back(std::move(node));
        child = std::prev(current->nodes.end());
      }
      level++;
      current = &*child;
    }

    return current;
  }

  void EmitCodeHeader(std::string &intf, std::string &impl) {
    std::string header =
        "(** Automatically generated by the FlatBuffers compiler\n\n";
    auto root_table = schema_->root_table();
    if (root_table != nullptr) {
      std::string root_type = root_table->name()->str();
      std::string root_file = root_table->declaration_file()->str();
      header += "    root type: " +
                CommentText(root_type + " (" + root_file + ")") + "\n";
    }
    header += "    flatc version: " + flatc_version_ + "\n*)\n\n";

    intf += header;
    impl += header;

    // runtime library
    // -32: unused value declaration, -39: unused rec flag
    impl += "[@@@warning \"-32-39\"]\n\n";

    impl += "module Rt = Flatbuffers.Runtime\n\n";

    intf += "module Rt = Flatbuffers.Runtime\n\n";

    for (const auto &alias : aliases_) {
      const std::string line =
          "module " + alias.second + " = " + alias.first + "\n\n";
      impl += line;
      intf += line;
    }
  }

  // Collect all FQ object/enum names contained within a node (recursively)
  void CollectNodeNames(const Node &node,
                        std::map<std::string, size_t> &map,
                        size_t child_idx) {
    if (node.object) map[node.object->name()->str()] = child_idx;
    if (node.enum_def) map[node.enum_def->name()->str()] = child_idx;
    for (const auto &child : node.nodes) {
      CollectNodeNames(child, map, child_idx);
    }
  }

  // Collect all objects contained within a node (recursively)
  void CollectNodeObjects(const Node &node,
                          std::vector<const r::Object *> &objects) {
    if (node.object) objects.push_back(node.object);
    for (const auto &child : node.nodes) {
      CollectNodeObjects(child, objects);
    }
  }

  // Return children indices in topological order (dependencies first)
  std::vector<size_t> SortedChildIndices(const Node &parent) {
    size_t n = parent.nodes.size();
    if (n <= 1) {
      std::vector<size_t> result;
      for (size_t i = 0; i < n; i++) result.push_back(i);
      return result;
    }

    // Map: FQ name -> which child index contains it
    std::map<std::string, size_t> name_to_child;
    for (size_t i = 0; i < n; i++) {
      CollectNodeNames(parent.nodes[i], name_to_child, i);
    }

    // Build dependency graph among children.
    // Recursively collect all objects inside each child and aggregate deps.
    std::vector<std::set<size_t>> deps(n);
    for (size_t i = 0; i < n; i++) {
      std::vector<const r::Object *> objects;
      CollectNodeObjects(parent.nodes[i], objects);
      for (auto obj : objects) {
        for (const auto &dep : GetDependencies(obj)) {
          auto it = name_to_child.find(dep);
          if (it != name_to_child.end() && it->second != i) {
            deps[i].insert(it->second);
          }
        }
      }
    }

    // Kahn's topological sort
    std::vector<std::vector<size_t>> rdeps(n);
    std::vector<size_t> in_degree(n, 0);
    for (size_t i = 0; i < n; i++) {
      in_degree[i] = deps[i].size();
      for (auto j : deps[i]) {
        rdeps[j].push_back(i);
      }
    }

    std::queue<size_t> queue;
    for (size_t i = 0; i < n; i++) {
      if (in_degree[i] == 0) queue.push(i);
    }

    std::vector<size_t> result;
    while (!queue.empty()) {
      size_t v = queue.front(); queue.pop();
      result.push_back(v);
      for (auto u : rdeps[v]) {
        if (--in_degree[u] == 0) queue.push(u);
      }
    }

    // Handle cycles: append remaining nodes
    if (result.size() < n) {
      std::set<size_t> in_result(result.begin(), result.end());
      for (size_t i = 0; i < n; i++) {
        if (!in_result.count(i)) result.push_back(i);
      }
    }

    return result;
  }

  std::string GenerateModuleDoc(const Node &node, int level) {
    std::string full_name;
    std::string declaring_file;

    if (node.enum_def) {
      full_name = node.enum_def->name()->str();
      declaring_file = node.enum_def->declaration_file()->str();
    } else if (node.object) {
      full_name = node.object->name()->str();
      declaring_file = node.object->declaration_file()->str();
    }

    std::string header;
    if (node.enum_def || node.object)
      header = " " + full_name + " (" + declaring_file + ")";
    if (node.enum_def)
      header = (node.enum_def->is_union() ? "Union" : "Enum") + header;
    else if (node.object)
      header = (node.object->is_struct() ? "Struct" : "Table") + header;

    std::string doc;
    if (node.enum_def) {
      doc = GenerateDocumentation(node.enum_def->documentation(), level,
                                  /*extra=*/header);
    } else if (node.object) {
      doc = GenerateDocumentation(node.object->documentation(), level,
                                  /*extra=*/header);
    }

    if (doc.empty() && !header.empty())
      doc = Indent(level) + "(* " + CommentText(header) + " *)\n";

    return doc;
  }

  // Strip 'private' from the signatures inside recursive groups, which seal
  // their modules: an enum declared `private Foo` could not be used as Foo.
  static std::string StripPrivate(const std::string &sig) {
    std::string result = sig;
    const std::string from = "type t = private ";
    const std::string to = "type t = ";
    size_t pos = 0;
    while ((pos = result.find(from, pos)) != std::string::npos) {
      result.replace(pos, from.length(), to);
      pos += to.length();
    }
    return result;
  }

  // The values EmitFacade adds are not part of the recursive signatures.
  static std::string StripFileValues(std::string sig) {
    for (const char *name : { "extension", "identifier" }) {
      const std::string line =
          std::string("val ") + name + " : string option\n";
      size_t pos;
      while ((pos = sig.find(line)) != std::string::npos) {
        const size_t begin = sig.rfind('\n', pos) + 1;
        sig.erase(begin, pos + line.size() - begin);
      }
    }
    return sig;
  }

  static std::string FullName(const Node &node) {
    if (node.object) return node.object->name()->str();
    if (node.enum_def) return node.enum_def->name()->str();
    return "";
  }

  void GenerateNode(const Node &node, int level, std::string &intf,
                    std::string &impl) {
    def_ = FullName(node);
    if (node.enum_def) {
      GenerateEnum(node.enum_def, level, intf, impl);
    } else if (node.object) {
      GenerateObject(node.object, level, intf, impl);
    }
  }

  // The interface of a module's body, nested as the namespaces are.
  std::string EmitModuleSig(const Node &node) {
    std::string sig, unused;
    GenerateNode(node, node.level + 1, sig, unused);

    bool first = true;
    for (auto idx : SortedChildIndices(node)) {
      const auto &child = node.nodes[idx];
      const std::string indent = Indent(child.level);
      std::string comment;
      if (!(child.enum_def || child.object))
        comment = " (* " + child.name + " *)";

      sig += (first ? "" : "\n") + GenerateModuleDoc(child, child.level) +
             indent + (first ? "module rec " : "and ") + child.name +
             " : sig\n" + EmitModuleSig(child) + indent + "end" + comment + "\n";
      first = false;
    }
    return sig;
  }

  struct Definition {
    std::string name, flat, doc, sig, impl;
    std::set<std::string> refs;
  };

  void CollectDefinitions(const Node &node, std::vector<Definition> &defs) {
    if (node.object || node.enum_def) {
      Definition def;
      def.name = FullName(node);
      def.flat = FlatName(def.name);
      def.doc = GenerateModuleDoc(node, 0);
      current_ = def.name;
      refs_.clear();
      GenerateNode(node, 1, def.sig, def.impl);
      current_.clear();
      def.refs = refs_;
      defs.push_back(std::move(def));
    }
    for (const auto &child : node.nodes) CollectDefinitions(child, defs);
  }

  // Tarjan's strongly connected components, dependencies first.
  static std::vector<std::vector<size_t>> Components(
      const std::vector<Definition> &defs) {
    std::map<std::string, size_t> ids;
    for (size_t i = 0; i < defs.size(); ++i) ids[defs[i].name] = i;

    std::vector<std::vector<size_t>> result;
    std::vector<size_t> index(defs.size(), 0), low(defs.size(), 0), stack;
    std::vector<bool> on_stack(defs.size(), false);
    size_t count = 0;
    std::function<void(size_t)> visit = [&](size_t v) {
      index[v] = low[v] = ++count;
      stack.push_back(v);
      on_stack[v] = true;
      for (const auto &ref : defs[v].refs) {
        const size_t w = ids.at(ref);
        if (!index[w]) {
          visit(w);
          low[v] = std::min(low[v], low[w]);
        } else if (on_stack[w]) {
          low[v] = std::min(low[v], index[w]);
        }
      }
      if (low[v] != index[v]) return;
      std::vector<size_t> component;
      do {
        component.push_back(stack.back());
        on_stack[stack.back()] = false;
        stack.pop_back();
      } while (component.back() != v);
      std::sort(component.begin(), component.end());
      result.push_back(std::move(component));
    };
    for (size_t i = 0; i < defs.size(); ++i) {
      if (!index[i]) visit(i);
    }
    return result;
  }

  // The public namespace tree, over the flat modules. The root table's file
  // values are added here: a recursive module of functions only is safe to
  // take part in any cycle.
  void EmitFacade(const Node &node, std::string &impl) {
    for (const auto &child : node.nodes) {
      const std::string indent = Indent(child.level);
      const std::string full_name = FullName(child);
      const bool is_root =
          child.object && child.object == schema_->root_table();
      if (!full_name.empty() && child.nodes.empty() && !is_root) {
        impl += indent + "module " + child.name + " = " + FlatName(full_name) +
                "\n";
        continue;
      }
      impl += indent + "module " + child.name + " = struct\n";
      if (!full_name.empty()) {
        impl += indent + "  include " + FlatName(full_name) + "\n";
      }
      EmitFacade(child, impl);
      if (is_root) {
        auto ext = schema_->file_ext()->str();
        impl += indent + "  let extension = " +
                (ext.empty() ? "None" : "Some " + StringLiteral(ext)) + "\n";
        auto ident = schema_->file_ident()->str();
        impl += indent + "  let identifier = " +
                (ident.empty() ? "None" : "Some " + StringLiteral(ident)) +
                "\n";
      }
      impl += indent + "end\n";
    }
  }

  // The implementation holds one module per definition, in dependency order,
  // and `module rec` only for the cycles.
  void EmitCode(std::string &intf, std::string &impl) {
    intf += EmitModuleSig(root_node_);

    std::vector<Definition> defs;
    CollectDefinitions(root_node_, defs);
    for (const auto &component : Components(defs)) {
      if (component.size() == 1) {
        const auto &def = defs[component.front()];
        impl += def.doc + "module " + def.flat + " = struct\n" + def.impl +
                "end\n\n";
        continue;
      }
      const char *keyword = "module rec ";
      for (auto i : component) {
        const auto &def = defs[i];
        impl += def.doc + keyword + def.flat + " : sig\n" +
                StripFileValues(StripPrivate(def.sig)) + "end = struct\n" +
                def.impl + "end\n\n";
        keyword = "and ";
      }
    }
    EmitFacade(root_node_, impl);
  }

  void WriteFiles(const std::string &intf, const std::string &impl) {
    // Preserve the established OCaml module name: the basename of the schema
    // declaring the root table, without a language-specific suffix. BFBS
    // generation does not carry flatc's parser-side filename options, and an
    // added `_generated` suffix would break existing module and build names.
    // Schemas without a root table use the historical stable fallback.
    auto root_table = schema_->root_table();
    std::string root_file =
        root_table ? root_table->declaration_file()->str() : "flatc_output";
    if (options_.ocaml_module_per_file) root_file = output_file_;
    const std::string impl_file =
        namer_.File(StripExtension(StripPath(root_file)));
    const std::string intf_file = impl_file + "i";

    const std::string impl_path = options_.output_path + impl_file;
    const std::string intf_path = options_.output_path + intf_file;
    options_.file_saver->SaveFile(intf_path.c_str(), intf, false);
    options_.file_saver->SaveFile(impl_path.c_str(), impl, false);
  }

  Node root_node_;
  int ident_counter_;
  // Separate from ident_counter_ so adding verifier callbacks does not
  // renumber the struct/union helper identifiers.
  int verify_counter_;
  std::map<std::string, std::string> enum_reader_idents_;
  std::map<std::string, std::string> union_vector_reader_idents_;
  std::map<std::string, std::string> verify_idents_;
  // Per file: the schema being compiled, the files of the definitions of
  // others, and the aliases of hidden file modules.
  std::string output_file_;
  std::map<std::string, std::string> external_;
  std::map<std::string, std::string> aliases_;
  // The definition being emitted.
  std::string def_;
  std::string current_;
  std::set<std::string> refs_;
  const std::string flatc_version_;
  const BfbsNamer namer_;
  CodeGenOptions options_;
};
}  // namespace

std::unique_ptr<CodeGenerator> NewOCamlBfbsGenerator(
    const std::string &flatc_version) {
  return std::unique_ptr<OCamlBfbsGenerator>(
      new OCamlBfbsGenerator(flatc_version));
}

}  // namespace flatbuffers
