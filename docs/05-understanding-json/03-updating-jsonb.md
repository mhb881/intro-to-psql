# PostgreSQL：更新 JSONB 数据

本节介绍如何直接在 PostgreSQL 中修改 `JSONB` 字段，而不是先把整段 JSON 取回应用程序、修改后再写回数据库。

核心思路是：**让 SQL 基于数据库中的当前值完成局部更新**，从而减少网络往返，并避免应用程序把过期的 JSON 整体覆盖回去。

---

## 1. 为什么应该在数据库中更新 JSONB

一种直观但不理想的做法是：

1. 应用程序查询数据库，取回整段 `metadata`。
2. 在应用程序中修改其中一个字段。
3. 把修改后的整段 JSON 再写回数据库。

这种做法有两个问题：

- **额外的网络往返**：只想修改一个字段，却需要先读取整段数据，再发送整段数据。
- **并发覆盖风险**：应用程序读取数据后，其他请求可能已经修改了同一行。此时应用程序再把旧数据修改后的完整 JSON 写回去，就可能覆盖其他请求刚刚提交的更新。

更合适的方式是直接发送一条 `UPDATE`，让 PostgreSQL 使用当前行中的 `metadata` 计算新值。

```mermaid
flowchart LR
    A[应用程序读取整段 JSON] --> B[应用程序修改数据]
    B --> C[写回整段 JSON]
    D[应用程序发送 UPDATE] --> E[PostgreSQL 基于当前行计算新值]
    E --> F[RETURNING 返回更新结果]
```

这里所说的“直接修改”是指**在数据库语句中完成 JSONB 值的更新**，并不意味着 PostgreSQL 在磁盘上只改写 JSON 文档中的几个字节。`UPDATE` 仍然遵循 PostgreSQL 的行版本与 MVCC 机制。

本节使用的操作符和函数（如 `||`、`-`、`jsonb_set`）面向 `JSONB`。如果现有字段是 `json`，需要先转换为 `jsonb` 才能使用这些 JSONB 更新操作；对于需要频繁更新的字段，通常更适合直接使用 `JSONB` 或独立的关系型列。

---

## 2. 更新顶层字段：合并操作符 `||`

`||` 可以连接两个 `JSONB` 值。对两个 JSONB 对象而言，它会合并**顶层键**：

- 原对象中没有的键会被添加。
- 两边存在同名键时，**右侧对象中的值会覆盖左侧对象中的值**。
- 这种合并不是递归合并，只处理顶层结构。

例如，只想把商品的 `price` 改为 `799`，可以把只包含 `price` 的新对象合并到原来的 `metadata` 中：

```sql
UPDATE products
SET metadata = metadata || '{"price": 799}'::jsonb
WHERE id = 1
RETURNING *;
```

原来的其他顶层字段会保留，`price` 则使用右侧对象中的新值。`||` 也可以一次合并多个顶层字段：

```sql
UPDATE products
SET metadata = metadata || '{"price": 799, "featured": true}'::jsonb
WHERE id = 1
RETURNING *;
```

---

### `RETURNING`：直接返回更新后的数据

`RETURNING` 可以返回这条 `UPDATE` 实际更新后的行或指定表达式的结果。这样应用程序无需为了确认更新结果再单独执行一次 `SELECT`。

```sql
UPDATE products
SET metadata = metadata || '{"price": 799}'::jsonb
WHERE id = 1
RETURNING id, metadata;
```

实际业务中不一定要返回整行。只需要确认价格时，可以只返回相应字段：

```sql
UPDATE products
SET metadata = metadata || '{"price": 799}'::jsonb
WHERE id = 1
RETURNING id, metadata ->> 'price' AS price;
```

---

## 3. 删除 JSONB 中的键：操作符 `-`

如果需要删除 JSON 对象中的某个顶层键，可以使用 `-`：

```sql
UPDATE products
SET metadata = metadata - 'price'
WHERE id = 1
RETURNING *;
```

这会删除 `metadata` 中的 `price` 键及其对应的值，其他键保持不变。

注意：这里的 `- 'price'` 删除的是**顶层键**。如果要删除嵌套路径中的字段，需要使用路径删除操作符 `#-`，而不是把 `-` 当作通用的深层删除操作。

---

## 4. 更新嵌套字段：函数 `jsonb_set`

`||` 适合更新顶层键，但它不会递归合并嵌套对象。

假设 `metadata` 中有这样的结构：

```json
{
  "price": 799,
  "specs": {
    "ram": "16GB",
    "cpu": "8-core"
  }
}
```

如果使用下面的语句：

```sql
UPDATE products
SET metadata = metadata || '{"specs": {"ram": "32GB"}}'::jsonb
WHERE id = 1;
```

右侧的 `specs` 会整体替换左侧的 `specs`，原来的 `cpu` 键因此会丢失。这不是我们想要的局部更新。

此时应该使用 `jsonb_set`。

---

### 基本语法

```sql
jsonb_set(target, path, new_value [, create_if_missing])
```

| 参数                | 含义                                            |
| ------------------- | ----------------------------------------------- |
| `target`            | 要修改的 JSONB 值，通常是**目标列**             |
| `path`              | `text[]` 路径，指定要修改的位置                 |
| `new_value`         | 要写入的新 JSONB 值                             |
| `create_if_missing` | 目标路径最后一级不存在时是否创建，默认是 `true` |

例如，只把 `specs.ram` 从 `16GB` 改为 `32GB`：

```sql
UPDATE products
SET metadata = jsonb_set(
    metadata,
    '{specs,ram}',
    '"32GB"'::jsonb
)
WHERE id = 1
RETURNING *;
```

`'{specs,ram}'` 是一个 `text[]` 路径，表示先进入 `specs`，再定位到 `ram`。`new_value` 必须是 JSONB 值，因此字符串需要包含 JSON 字符串本身的双引号：`'"32GB"'::jsonb`。

更新后，`specs.ram` 变为 `32GB`，同一对象中的 `cpu` 等其他键会保留。

---

### 目标键不存在时会怎样

`jsonb_set` 的 `create_if_missing` 默认值是 `true`。如果路径的**最后一级**不存在，PostgreSQL 会创建这个键：

```sql
UPDATE products
SET metadata = jsonb_set(
    metadata,
    '{specs,foobar}',
    '"FGB"'::jsonb
)
WHERE id = 1
RETURNING *;
```

有一个重要限制：**路径中更前面的层级必须已经存在**。

例如，`specs` 必须存在，`jsonb_set` 才能在其中创建 `foobar`。如果前面的路径步骤不存在，函数会原样返回目标 JSONB 值，不会自动创建整条中间路径。

若不希望创建最后一级键，可以将第四个参数设为 `false`：

```sql
jsonb_set(metadata, '{specs,foobar}', '"FGB"'::jsonb, false)
```

---

## 5. 根据当前值进行相对更新

前面的例子都是把字段设置为一个预先确定的值。实际业务中，**更新操作经常取决于字段当前的值**，例如：

- 在现有价格上增加一定金额；
- 商品售出一件后，将库存减一。

这类操作不需要先把当前值读取到应用程序中。可以在同一条 SQL 中完成**提取、类型转换、计算和写回**。

---

### 价格增加指定数值

课程示例使用整数价格，将当前价格增加 `100`：

```sql
UPDATE products
SET metadata = jsonb_set(
    metadata,
    '{price}',
    to_jsonb((metadata ->> 'price')::integer + 100)
)
WHERE id = 1
RETURNING *;
```

执行过程如下：

1. `metadata ->> 'price'` 使用 `->>` 提取价格，并返回 `text`。
2. `::integer` 将文本转换为整数。
3. `+ 100` 根据当前价格计算新价格。
4. `to_jsonb(...)` 将计算结果转换为 JSONB 值。
5. `jsonb_set(...)` 将新值写回 `price` 路径。

需要注意，课程示例使用 `integer` 是因为演示值是整数。如果价格可能包含小数，应使用 `numeric`，避免整数转换失败或丢失小数部分。例如：

```sql
to_jsonb((metadata ->> 'price')::numeric + 100.00)
```

---

### 库存减少一件

库存更新也是相同的模式：提取当前库存、转换为整数、减一，再写回 JSONB。

```sql
UPDATE products
SET metadata = jsonb_set(
    metadata,
    '{stock}',
    to_jsonb((metadata ->> 'stock')::integer - 1)
)
WHERE id = 1
RETURNING *;
```

这条语句不需要应用程序预先知道库存数量。数据库会根据更新时的行数据计算新库存。

如果库存不能小于零，可以增加条件：

```sql
UPDATE products
SET metadata = jsonb_set(
    metadata,
    '{stock}',
    to_jsonb((metadata ->> 'stock')::integer - 1)
)
WHERE id = 1
  AND (metadata ->> 'stock')::integer > 0
RETURNING id, metadata ->> 'stock' AS stock;
```

如果库存字段不存在、为非数字文本或为 `NULL`，上述类型转换可能失败或无法得到预期结果。生产环境应确保数据形状和类型符合预期。

对库存、价格等关键业务字段，通常也值得考虑使用独立列及相应约束。

---

### 为什么相对更新有助于处理并发

`stock = stock - 1` 这样的计算由数据库在 `UPDATE` 中完成，而不是由应用程序拿着先前读取的旧值计算后再覆盖回去。

- 在 PostgreSQL 默认的 `READ COMMITTED` 隔离级别下，多个事务更新同一行时会通过行级更新锁协调；
- 等待中的更新在前一个事务提交后，会尝试作用于更新后的行版本。

因此，对同一行执行这种简单的相对更新，可以避免典型的“读取旧库存后再写回旧值减一”所造成的丢失更新。

这并不意味着所有业务并发问题都自动解决。跨多行的业务规则、更复杂的条件判断或更高隔离级别，仍然需要根据事务隔离、约束和锁策略进行设计。

---

## 6. 选择合适的更新方式

| 需求               | 操作                                             | 说明                                   |
| ------------------ | ------------------------------------------------ | -------------------------------------- |
| 添加或替换顶层键   | `||`                                             | 同名键由右侧值覆盖；不递归合并嵌套对象 |
| 删除顶层键         | `-`                                              | 删除键及其值                           |
| 修改嵌套路径中的值 | `jsonb_set`                                      | 精确定位路径，保留周围的其他字段       |
| 根据当前值计算新值 | 提取操作符 + 类型转换 + `to_jsonb` + `jsonb_set` | 在一条 `UPDATE` 中完成计算与写回       |
| 获取更新后的结果   | `RETURNING`                                      | 在同一条语句中返回更新后的行或指定字段 |

---

## 7. 课程中的工程取舍

- **避免把整段 JSON 拉到应用程序再写回。** 只修改一个字段时，让数据库直接完成局部更新，可以减少网络往返，也能避免用过期 JSON 覆盖其他更新。
- **`||` 只适合顶层合并。** 更新嵌套对象中的单个键时，使用 `jsonb_set`，否则可能替换整个子对象并丢失同级字段。
- **使用 `RETURNING` 获取更新结果。** 不必为了查看更新结果再发起一次查询。
- **关键且频繁访问的字段应考虑提升为普通列。** 课程前面提到过，像 `price` 这样的字段如果经常参与查询或计算，放在顶层关系型列中会更直接，也不必每次提取并转换类型。JSONB 更适合存放结构不完全固定的元数据。

---

## 参考资料

- [PostgreSQL 官方文档：JSON Functions and Operators](https://www.postgresql.org/docs/current/functions-json.html) — `jsonb` 操作符、`jsonb_set` 的参数与路径行为。
- [PostgreSQL 官方文档：UPDATE](https://www.postgresql.org/docs/current/sql-update.html) — `UPDATE` 与 `RETURNING` 的语义。
- [PostgreSQL 官方文档：Transaction Isolation](https://www.postgresql.org/docs/current/transaction-iso.html) — 并发更新在不同事务隔离级别下的行为。