# PostgreSQL：从 JSON 创建生成列（Generated Columns）

## 1. 为什么需要生成列

使用 `JSONB` 保存元数据，可以容纳不同类型产品各自不同的属性。但随着业务变化，原本只是元数据的一部分字段，可能逐渐变成经常查询、筛选或排序的核心字段。

例如，产品价格最初放在 `metadata` 中：

```json
{
  "price": 79,
  "stock": 15,
  "specs": {
    "ram": "32GB",
    "cpu": "..."
  }
}
```

当应用频繁按价格筛选产品时，每次都要从 JSONB 中提取 `price` 并转换类型：

```sql
SELECT
    id,
    name,
    (metadata ->> 'price')::INTEGER AS price
FROM products;
```

这种写法可以正常工作，但查询时需要重复编写提取和类型转换表达式。若价格已经成为重要字段，将它作为普通列使用通常更方便，也便于添加约束和索引。

此时可以使用 **Generated Column（生成列）**：让 PostgreSQL 根据同一行中的其他列自动计算出一个列值。

---

## 2. 生成列的工作方式

生成列**可以理解为数据库表中的公式列**，类似电子表格中的计算单元格：**公式依赖其他单元格，输入变化后，计算结果也随之更新**。

在 PostgreSQL 中，生成列的计算规则**由数据库负责**。应用不需要在每次写入时自行计算并同步该列。

### 创建价格生成列

先从 JSONB 中提取 `price`，再将文本转换为整数：

```sql
(metadata ->> 'price')::INTEGER
```

然后通过 `ALTER TABLE` 添加生成列：

```sql
ALTER TABLE products
ADD COLUMN price INTEGER
GENERATED ALWAYS AS (
    (metadata ->> 'price')::INTEGER
) STORED;
```

这段定义包含三个部分：

- `ADD COLUMN price INTEGER`：添加一个名为 `price`、类型为 `INTEGER` 的列。
- `GENERATED ALWAYS AS (...)`：声明该列由表达式计算，不能由应用直接指定值。
- `STORED`：计算结果会被**写入磁盘并实际存储**，而不是每次读取时才计算。

添加后，可以像访问普通列一样访问 `price`：

```sql
SELECT *
FROM products;

SELECT id, name, price
FROM products;
```

---

### 生成列与普通列的区别

| 对比项         | 普通列                           | 生成列                                                       |
| -------------- | -------------------------------- | ------------------------------------------------------------ |
| 值的来源       | 通常由 `INSERT` 或 `UPDATE` 提供 | 由生成表达式计算                                             |
| 能否直接指定值 | 可以，受约束等规则限制           | 不能自己手动填数。写数据时要么直接省略这一列，要么填个 `DEFAULT`，让数据库按公式自动算出来。 |
| 依赖其他列     | 不要求                           | 通常依赖同一行的其他列                                       |
| 数据维护       | 应用或数据库写入逻辑负责         | PostgreSQL 自动维护                                          |

---

## 3. 修改源数据时，生成列会自动更新

生成列的一个重要特性是：它与源列保持自动同步。

例如，修改产品 `id = 1` 的 JSONB 元数据中的价格：

```sql
UPDATE products
SET metadata = metadata || '{"price":79}'
WHERE id = 1
RETURNING id, price;
```

这里更新的是 `metadata`，而不是生成列 `price`。由于 `price` 的计算表达式依赖 `metadata`，PostgreSQL 会在更新行时重新计算生成列，并通过 `RETURNING` 返回更新后的值。

因此，应用仍然可以沿用原来的写入方式：只更新 JSONB 数据，不必额外维护一份价格值。

---

### 生成列不能直接更新

下面的操作会报错：

```sql
UPDATE products
SET price = 799
WHERE id = 1
RETURNING id, price;
```

原因是 `price` 是生成列，其值由表达式决定，不能由用户直接写入。需要改变价格时，应修改表达式依赖的源列 `metadata`。

---

## 4. 生成列的查询与索引

生成列可以像普通列一样出现在查询条件中：

```sql
SELECT id, name, price
FROM products
WHERE price < 100;
```

对于经常按价格筛选的场景，可以在生成列上创建索引：

```sql
CREATE INDEX products_price_idx
ON products (price);
```

这样，查询可以直接使用 `price` 列及其索引，不必在每条查询中重复写 JSONB 提取和类型转换表达式。索引是否能带来收益仍取决于数据分布和查询方式，应结合实际查询计划判断。

---

## 5. 生成表达式的限制与设计注意事项

生成列并不是任意 SQL 表达式都可以使用。主要限制包括：

- **必须是不可变表达式（immutable）**：相同输入必须得到相同结果，不能依赖当前时间或随机数等变化因素。
- **只能引用当前行**：不能通过子查询或引用其他表来计算。
- **不能引用其他生成列**：生成表达式不能依赖同一表中的另一生成列。
- **不能直接写入生成列**：插入或更新时，应修改其依赖的普通列。

还需要注意源 JSON 数据与目标列类型的一致性。课程示例使用 `INTEGER`：

```sql
(metadata ->> 'price')::INTEGER
```

这要求 `price` 的文本值能够转换为整数。如果价格使用 `9.99` 这样的十进制形式，转换为 `INTEGER` 就不合适，应根据数据约定使用适当的 `NUMERIC` 类型，例如：

```sql
(metadata ->> 'price')::NUMERIC(10, 2)
```

如果 JSON 中缺少 `price`，提取结果为 `NULL`，生成列也会得到 `NULL`；如果字段存在但值无法转换为目标类型，写入可能失败。

因此，创建生成列前应检查已有数据是否符合转换规则。

---

### PostgreSQL 版本差异：STORED 与 VIRTUAL

课程示例显式使用 `STORED`。不同 PostgreSQL 版本对生成列类型的支持有所不同：

| PostgreSQL 版本      | 支持情况                                                 |
| -------------------- | -------------------------------------------------------- |
| PostgreSQL 17 及以前 | 只支持 `STORED` 生成列                                   |
| PostgreSQL 18 起     | 支持 `STORED` 和 `VIRTUAL`；未显式指定时默认为 `VIRTUAL` |

两者的区别：

- `STORED`：在插入或更新行时计算，并将结果存储在磁盘上。
- `VIRTUAL`：读取时计算，不单独占用列存储空间。

显式写出 `STORED` 可以清楚表达存储方式，也能兼容只支持存储生成列的旧版本。虚拟生成列还存在额外限制，例如生成表达式不能使用用户自定义函数或类型。

---

## 6. 讲师的设计思路与取舍

讲师先前给出的数据建模建议是：**已知类型明确、结构稳定且重要的字段，优先放在表的顶层列；JSON 更适合保存结构不固定的元数据。**

但数据模型并非创建后就永远不变。某个字段可能最初只是元数据，后来因为业务变化而成为频繁查询、筛选甚至需要索引的字段。

讲师认为，生成列可以弥补这种早期建模选择带来的不便：不必立即修改应用的数据写入逻辑，而是让数据库从现有 JSONB 字段中计算出一列，并负责持续同步。

讲师也强调，这类表达式更接近数据模型中的派生数据，而不是必须放在应用层的业务流程逻辑。将其交给 PostgreSQL 管理，可以避免不同应用入口各自维护价格字段，减少数据不一致的风险。

对于大型生产表，新增 `STORED` 生成列前还应评估现有数据的计算成本、DDL 锁影响及迁移窗口；不要未经评估就直接在高负载环境中执行表结构变更。

---

## 7. 本节示例汇总

```sql
-- 直接从 JSONB 提取价格，并转换为整数
SELECT
    *,
    (metadata ->> 'price')::INTEGER AS price
FROM products;

-- 添加存储生成列
ALTER TABLE products
ADD COLUMN price INTEGER
GENERATED ALWAYS AS (
    (metadata ->> 'price')::INTEGER
) STORED;

-- 查看生成列
SELECT *
FROM products;

SELECT id, name, price
FROM products;

-- 更新 JSONB 源字段，生成列会自动重新计算
UPDATE products
SET metadata = metadata || '{"price":79}'
WHERE id = 1
RETURNING id, price;

-- 查看更新结果
SELECT *
FROM products
WHERE id = 1;

-- 不能直接更新生成列：此语句会报错
UPDATE products
SET price = 799
WHERE id = 1
RETURNING id, price;
```

---

## 核心思路

生成列解决的是一个数据建模问题：**当 JSONB 中的某个字段逐渐变成重要的结构化数据时，可以通过生成列把它映射为普通列，而不必让应用重复负责提取、转换和同步。**

```mermaid
%%{init: {
  "theme": "base",
  "themeVariables": {
    "fontFamily": "system-ui, -apple-system, 'Segoe UI', 'PingFang SC', 'Microsoft YaHei', sans-serif",
    "fontSize": "14px",
    "lineColor": "#a0b3c6",
    "primaryColor": "#e8f1ff",
    "primaryBorderColor": "#b5cbf5",
    "primaryTextColor": "#0a3d91"
  },
  "flowchart": {
    "htmlLabels": true,
    "curve": "linear",
    "nodeSpacing": 40,
    "rankSpacing": 50
  }
}}%%
flowchart TD
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>更新 JSONB metadata</div>"]:::box --> B["<div style='text-align:center; line-height:1.4; font-weight:bold;'>PostgreSQL 执行生成表达式</div>"]:::box
    B --> C["<div style='text-align:center; line-height:1.4; font-weight:bold;'>重新计算 price</div>"]:::box
    C --> D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>保存生成列的值</div>"]:::box
    D --> E["<div style='text-align:center; line-height:1.4; font-weight:bold;'>查询或建立索引时使用 price</div>"]:::box

    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

---

**参考资料**

- [PostgreSQL 官方文档：Generated Columns](https://www.postgresql.org/docs/current/ddl-generated-columns.html)
- [PostgreSQL 18 官方文档：CREATE TABLE](https://www.postgresql.org/docs/18/sql-createtable.html)
- [PostgreSQL 16 官方文档：Generated Columns](https://www.postgresql.org/docs/16/ddl-generated-columns.html)