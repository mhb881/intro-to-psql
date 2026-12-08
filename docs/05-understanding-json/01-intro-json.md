# PostgreSQL — Introduction to JSON

PostgreSQL 提供 `json` 和 `jsonb` 两种 JSON 数据类型。它们都能存储并验证 JSON 数据，但底层存储方式不同，因此在原始内容保留、查询处理和索引能力上有所区别。

---

## 1. 什么时候应该使用 JSON？

JSON 适合存储结构灵活、字段不固定，或通常作为整体保存的数据，例如第三方 API 返回的 payload、事件上下文和可扩展属性。

但不应把所有字段都塞进 JSON。对于结构稳定、经常参与筛选、排序、关联或约束的数据，优先使用普通关系型列：

- 可以为字段选择合适的 SQL 数据类型，例如 `integer`、`boolean`、`timestamptz`。
- 可以直接建立 `NOT NULL`、`UNIQUE`、`CHECK` 和外键等约束。
- 查询和索引不必每次都从 JSON 文档中提取字段。

例如，用户的邮箱、状态和创建时间通常适合独立成列；不固定的第三方响应内容或可选扩展属性，则可以放在 `jsonb` 列中。

```sql
CREATE TABLE api_events (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_type  text NOT NULL,
    occurred_at timestamptz NOT NULL DEFAULT now(),
    payload     jsonb NOT NULL
);
```

关系型列与 JSON 并不冲突。实际系统经常采用混合设计：稳定且重要的数据放在列中，变化频繁或结构不固定的部分放在 JSON 中。

---

## 2. JSON 与 JSONB 的区别

### `json`：保留输入文本

`json` 将输入内容作为文本保存，并在后续处理时按需解析。因此它会保留原始文本中的：

- 空白字符和缩进；
- JSON 对象中键的输入顺序；
- 重复出现的键值对。

```sql
CREATE TABLE users_json (
    id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    data json NOT NULL
);

INSERT INTO users_json (data)
VALUES ('{"name": "Alice",    "age": 30, "city": "NYC"}');

INSERT INTO users_json (data)
VALUES ('{"name": "John Doe", "age": 24, "name": "Bob"}');

SELECT data FROM users_json;
```

第二条记录中的 `name` 出现了两次。`json` 会在存储文本中**保留**这两个键值对。

但 PostgreSQL 的 JSON 处理函数在**解释**重复键时，会把最后一个值视为有效值。

因此，`json` 适合确实需要保留原始 JSON 文本表示的场景，例如需要留存输入格式的日志或原始 payload。它不是保存任意原始字节的通用归档机制。

如果需要逐字节保留 HTTP 请求（包括编码、传输层细节等），应另行保存原始字节或原始文本。

---

### `jsonb`：解析后以分解的二进制格式存储

`jsonb` 在写入时会解析 JSON，并以分解后的二进制格式存储。它不会保留原始文本格式：

- 不保留无意义的空白字符；
- 不保留对象键的输入顺序；
- 不保留重复键；重复键只留下最后一个值。

```sql
CREATE TABLE users_jsonb (
    id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    data jsonb NOT NULL
);

INSERT INTO users_jsonb (data)
VALUES ('{"name": "Alice",    "age": 30, "city": "NYC"}');

INSERT INTO users_jsonb (data)
VALUES ('{"name": "John Doe", "age": 24, "name": "Bob"}');

SELECT data FROM users_jsonb;
```

第二条记录经过 `jsonb` 处理后，只保留 `name = 'Bob'`。对象键的显示顺序也可能与输入顺序不同，不应依赖其顺序。

### 对比

| 特性           | `json`                                                  | `jsonb`                         |
| -------------- | ------------------------------------------------------- | ------------------------------- |
| 存储方式       | 原始 JSON 文本                                          | 分解后的二进制表示              |
| 输入时解析     | 验证 JSON，保留输入文本                                 | 解析并转换后存储                |
| 保留空白       | 是                                                      | 否                              |
| 保留对象键顺序 | 是                                                      | 否                              |
| 保留重复键     | 是；处理时最后一个值有效                                | 否；只保留最后一个值            |
| 后续处理       | 使用时通常需要重新解析                                  | 无需每次从原始文本重新解析      |
| 索引           | 不支持针对 JSON 文档的 GIN 索引；可对提取表达式建立索引 | 支持 GIN 等索引，适合结构化查询 |
| 典型用途       | 需要保留输入文本表示                                    | 需要查询、筛选或操作 JSON 内容  |

`jsonb` 写入时需要额外解析和转换，因此写入成本可能略高，但在后续处理和查询方面通常更有优势。

对大多数需要在数据库中查询 JSON 内容的应用，优先考虑 `jsonb`。

---

## 3. JSONB 索引与查询性能

`jsonb` 的优势不只是存储格式。PostgreSQL 可以为 `jsonb` 建立 GIN 索引，用于加速键存在性、包含关系等 JSON 查询。

例如，查询 `payload` 中 `customer_id` 为 `42` 的事件：

```sql
SELECT *
FROM api_events
WHERE payload @> '{"customer_id": 42}'::jsonb;
```

可以为 JSONB 列建立 GIN 索引：

```sql
CREATE INDEX api_events_payload_gin_idx
ON api_events
USING GIN (payload);
```

GIN 索引并不是自动存在的，也不是给 JSONB 建立索引后所有 JSON 查询都会自动变快。能否使用索引取决于查询表达式、操作符和索引操作符类。应结合真实查询通过 `EXPLAIN (ANALYZE, BUFFERS)` 检查执行计划。

对于经常按某个 JSON 字段查询的场景，也可以建立表达式索引。例如：

```sql
CREATE INDEX api_events_customer_id_idx
ON api_events ((payload ->> 'customer_id'));

SELECT *
FROM api_events
WHERE payload ->> 'customer_id' = '42';
```

如果某个 JSON 字段已经成为核心业务字段，并频繁用于过滤、排序、关联或约束，通常应该考虑将它提升为独立列，而不是不断依赖 JSON 提取和表达式索引。

---

## 4. 选择建议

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
    %% ================= 节点定义 =================
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>需要在 PostgreSQL<br>中保存数据</div>"]:::box
    
    B["<div style='text-align:center; line-height:1.4; font-weight:bold; padding:4px 16px;'>数据结构是否稳定？</div>"]:::dashBox
    
    C["<div style='text-align:center; line-height:1.4; font-weight:bold; padding:4px 16px;'>字段是否经常查询、排序、关联<br>或约束？</div>"]:::dashBox
    
    D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>使用普通 SQL 列</div>"]:::box
    E["<div style='text-align:center; line-height:1.4; font-weight:bold;'>根据整体数据形态选择列或<br>JSON</div>"]:::box
    
    F["<div style='text-align:center; line-height:1.4; font-weight:bold; padding:4px 16px;'>是否需要查询或操作 JSON<br>内部字段？</div>"]:::dashBox
    
    G["<div style='text-align:center; line-height:1.4; font-weight:bold;'>优先使用 jsonb</div>"]:::box
    
    H["<div style='text-align:center; line-height:1.4; font-weight:bold; padding:4px 16px;'>是否必须保留输入文本表示？</div>"]:::dashBox
    
    I["<div style='text-align:center; line-height:1.4; font-weight:bold;'>使用 json</div>"]:::box

    %% ================= 连线关系 =================
    A --> B
    
    %% 左侧主干
    B -->|"<div style='font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>是</div>"| C
    C -->|"<div style='font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>是</div>"| D
    C -->|"<div style='font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>否</div>"| E
    
    %% 右侧主干
    B -->|"<div style='font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>否</div>"| F
    F -->|"<div style='font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>是</div>"| G
    F -->|"<div style='font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>否</div>"| H
    
    %% 末级分叉与汇聚
    H -->|"<div style='font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>是</div>"| I
    H -->|"<div style='font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>否</div>"| G

    %% ================= 样式定义 =================
    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    classDef dashBox fill:#f4f8ff,stroke:#9bc3f5,stroke-width:1.5px,stroke-dasharray: 4 4,color:#0a3d91,rx:10px,ry:10px
    
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

- **使用普通列**：数据结构明确，字段是业务模型的一部分，且经常需要查询或施加约束。
- **使用 `jsonb`**：结构有一定变化，需要在数据库中检索、筛选、提取或更新内部字段。这是一般应用的默认选择。
- **使用 `json`**：确实需要保留输入 JSON 的空白、键顺序或重复键等文本表示特征。

不要仅仅因为 JSON 灵活，就把它当作关系型建模的替代品。JSONB 提供了灵活性和查询能力，但不会自动替代关系型列的类型约束、外键关系和数据完整性设计。

---

## 参考

- [PostgreSQL 官方文档：JSON Types](https://www.postgresql.org/docs/current/datatype-json.html)
- [PostgreSQL 官方文档：JSON Functions and Operators](https://www.postgresql.org/docs/current/functions-json.html)