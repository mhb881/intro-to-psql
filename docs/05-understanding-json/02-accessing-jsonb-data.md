修复后的 Markdown 如下：

# PostgreSQL：访问 JSONB 数据

本节介绍如何从 PostgreSQL 的 JSON 数据中提取字段、访问嵌套结构，并将提取结果转换成可以参与 SQL 运算的类型。核心是理解四个操作符的返回类型：`->`、`->>`、`#>` 和 `#>>`。

---

## 1. JSON 与 JSONB 的访问方式

PostgreSQL 提供 `json` 和 `jsonb` 两种类型来保存 JSON 数据。它们都支持本节介绍的字段与路径提取操作符，因此**使用 `json` 列时，不需要为了使用 `->` 或 `->>` 而先转换成 `jsonb`**。

两者的主要区别在存储和处理方式：

- `json` 保存输入文本的原样副本；每次处理时，PostgreSQL 都需要重新解析文本。
- `jsonb` 将数据保存为分解后的二进制格式，写入时需要额外转换，但后续处理通常更高效，并且支持更多操作符和索引能力。
- `json` 会保留输入中的空白、对象键顺序和重复键；`jsonb` 不保留这些文本细节，重复键只保留最后一个值。

一般而言，如果应用需要频繁查询和处理 JSON 内容，优先考虑 `jsonb`。只有在确实需要保留原始文本格式等特殊场景时，才考虑使用 `json`。

> **课程内容校正**：课程口述中提到 JSON 字段必须先转成 JSONB 才能使用访问操作符，这一点并不准确。PostgreSQL 官方文档明确列出，`json` 和 `jsonb` 都支持 `->`、`->>`、`#>`、`#>>`。如果列本身是 `json`，提取结果中的 JSON 类型也会是 `json`，而不是 `jsonb`。

---

## 2. 使用 `->` 与 `->>` 提取字段

假设 `products` 表有一个 `metadata` 列，用来保存产品元数据。不同类型的产品可能有不同规格，因此规格信息适合放在 JSON 对象中。

以下示例假设 `metadata` 的类型为 `jsonb`。

### `->`：提取 JSON 值

`->` 根据键名或数组下标提取一个 JSON 字段，返回值仍然是 `jsonb`：

```sql
SELECT
    id,
    "name",
    metadata -> 'price' AS price
FROM products;
```

访问嵌套对象时，可以连续使用 `->`：

```sql
SELECT
    id,
    "name",
    metadata -> 'specs' -> 'ram' AS ram
FROM products;
```

这里先从 `metadata` 中提取 `specs`，得到一个 JSONB 子对象；再从这个子对象中提取 `ram`。**整个过程仍然保留 JSONB 类型，因此可以继续向更深层遍历**。

如果提取的是 JSON 字符串，查询结果会保留 JSON 字符串的引号。

例如，`"16GB"` 仍然是一个 JSONB 字符串值，而不是普通 SQL 文本。

可以使用 `pg_typeof()` 检查表达式的 SQL 类型：

```sql
SELECT
    id,
    "name",
    metadata -> 'specs' AS specs,
    pg_typeof(metadata -> 'specs') AS specs_type
FROM products;
```

---

### `->>`：提取为 SQL 文本

如果最终需要的是普通文本，而不是 JSON 值，使用 `->>`。它会提取字段并返回 `text`：

```sql
SELECT
    id,
    "name",
    metadata -> 'specs' ->> 'ram' AS ram
FROM products;
```

与 `->` 不同，`->>` 返回的字符串不会带有 JSON 字符串本身的引号。它适合用于最终取值，但返回类型始终是 `text`，即使 JSON 中原本存储的是数字。

可以通过 `pg_typeof()` 对比两种操作符的返回类型：

```sql
SELECT
    pg_typeof(metadata -> 'specs' -> 'ram') AS json_value_type,
    pg_typeof(metadata -> 'specs' ->> 'ram') AS text_value_type
FROM products;
```

对于 `jsonb` 列，前者返回 `jsonb`，后者返回 `text`。如果左侧输入列是 `json`，前者则返回 `json`。

---

## 3. 将提取结果转换成目标类型

`->>` 和 `#>>` 返回的是 `text`，并不会根据 JSON 中原始值的外观自动转换成 SQL 数值类型。

例如，`dpi` 在 JSON 中是一个数字：

```sql
SELECT
    id,
    "name",
    metadata -> 'specs' ->> 'dpi' AS dpi,
    pg_typeof(metadata -> 'specs' ->> 'dpi') AS dpi_type
FROM products;
```

即使结果显示为 `1600`，其 SQL 类型仍然是 `text`。需要进行数值比较或算术运算时，应显式转换类型：

```sql
SELECT
    id,
    "name",
    (metadata -> 'specs' ->> 'dpi')::integer AS dpi,
    pg_typeof(
        (metadata -> 'specs' ->> 'dpi')::integer
    ) AS dpi_type
FROM products;
```

`::integer` 是 **PostgreSQL 的类型转换语法**。根据实际数据，还可以转换为 `numeric`、`boolean`、`date` 等其他合适类型。

**需要记住：**

- `->`：返回 JSON 值，适合继续遍历嵌套结构。
- `->>`：返回 `text`，适合取出最终字段。
- `->>` 得到文本后，如需进行数值或其他类型的运算，应显式转换。

```mermaid
flowchart LR
    A[metadata: jsonb] -->|-> 'specs'| B[specs: jsonb]
    B -->|->> 'dpi'| C[dpi: text]
    C -->|::integer| D[dpi: integer]
```

---

## 4. 使用路径操作符 `#>` 与 `#>>`

当 JSON 层级较深时，连续书写多个 `->` 可能显得冗长。PostgreSQL 还提供了路径形式的操作符：

- `#>`：按给定路径提取 JSON 值，返回与输入列对应的 `json` 或 `jsonb` 类型。
- `#>>`：按给定路径提取值，返回 `text`。

路径写在文本数组中，数组元素依次表示对象键或数组下标。例如：

```sql
SELECT
    id,
    "name",
    metadata #> '{specs,ram}' AS ram_json,
    metadata #>> '{specs,ram}' AS ram_text
FROM products;
```

这两种写法分别等价于：

```sql
-- 返回 JSONB
metadata -> 'specs' -> 'ram'

-- 返回 text
metadata -> 'specs' ->> 'ram'
```

如果路径中包含数组，可以使用数组下标；JSON 数组下标从 `0` 开始。例如，`'{specs,items,0,name}'` 表示依次访问 `specs`、`items` 数组的第一个元素，再访问其中的 `name` 字段。

路径操作符的作用与箭头操作符相同，主要区别在于表达方式。层级较深时，路径形式通常更紧凑。

---

## 5. 缺失路径与查询条件

### 路径不存在时返回 `NULL`

如果指定的键、数组元素或路径不存在，或者当前 JSON 结构不符合访问要求，字段提取操作符会返回 SQL `NULL`，而不是因为路径缺失直接报错：

```sql
SELECT
    id,
    "name",
    metadata #> '{specs,foo,bar}' AS nested_value
FROM products;
```

同样的行为也适用于连续使用 `->` 的写法。访问链遇到不存在的字段后，结果会成为 `NULL`。

这对结构不完全一致的 JSON 数据很有用：不同产品可以拥有不同的规格字段，查询某个产品不存在的字段时不会仅仅因为字段缺失而失败。

但要注意，**路径访问返回 `NULL`，不代表后续所有操作都不会报错**。例如，字段存在但内容是无法转换成整数的文本时，执行 `::integer` 仍可能报错。因此，数据类型和数据格式仍应受到约束或校验。

---

### 在 `WHERE` 中使用 JSON 字段

提取表达式也可以用于 `WHERE`。例如，筛选价格小于 `100` 的产品：

```sql
SELECT
    id,
    "name",
    (metadata ->> 'price')::integer AS price,
    metadata
FROM products
WHERE (metadata ->> 'price')::integer < 100;
```

这里必须将 `price` 转成整数，因为 `->>` 返回的是 `text`。直接把文本结果与整数 `100` 比较，会遇到类型不匹配的问题。

如果把文本与文本比较，比较语义也会是文本比较，而不是数值比较。因此，凡是要按数值大小筛选、排序或计算，都应先转换为适当的数值类型。

---

## 6. 数据建模上的取舍

课程使用产品元数据作为示例：不同产品可能具有不同规格，例如笔记本电脑有 RAM 信息，而其他产品未必有。这类差异较大的附加信息适合放入 JSONB 字段。

但讲师特别指出，**价格 `price` 更适合放在表的顶层列中**，而不是长期放在 JSON 对象内部。原因是价格通常是业务中的重要字段，也可能经常参与筛选和比较。若将其放在 JSON 中，每次查询都需要提取字段并转换类型：

```sql
(metadata ->> 'price')::integer
```

如果它是独立的整数或数值列，查询就可以直接写成：

```sql
WHERE price < 100
```

这也避免了反复进行 JSON 字段提取和类型转换。

可以据此把字段大致分为两类：

- **适合放在 JSONB 中**：结构可能因记录而异、主要作为补充信息的元数据或产品规格。
- **更适合成为普通列**：核心业务字段，以及经常用于筛选、排序、聚合或需要明确数据类型约束的字段。

JSONB 提供灵活性，但不意味着应该把所有字段都塞进一个 JSON 对象。关系型列与 JSONB 应根据数据结构和查询方式配合使用。

---

## 本节要点

| 操作符 / 语法     | 用途                       | 返回类型                      |
| ----------------- | -------------------------- | ----------------------------- |
| `->`              | 按键或数组下标提取 JSON 值 | 与输入对应：`json` 或 `jsonb` |
| `->>`             | 按键或数组下标提取文本     | `text`                        |
| `#>`              | 按路径提取 JSON 值         | 与输入对应：`json` 或 `jsonb` |
| `#>>`             | 按路径提取文本             | `text`                        |
| `::integer`       | 将提取出的文本转换为整数   | `integer`                     |
| `pg_typeof(expr)` | 查看表达式的 SQL 数据类型  | `regtype`                     |

记忆这组操作符时，可以抓住一个原则：**遍历嵌套结构时保留 JSON 类型；取出最终值后，根据使用目的决定是否转成文本或其他 SQL 类型。**

---

## 参考资料

- [PostgreSQL Documentation — JSON Functions and Operators](https://www.postgresql.org/docs/current/functions-json.html)
- [PostgreSQL Documentation — JSON Types](https://www.postgresql.org/docs/current/datatype-json.html)