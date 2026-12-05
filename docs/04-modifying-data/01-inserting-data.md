# Modifying Data — Inserting Data

`INSERT` 用于向表中添加新记录。

本节重点介绍四件事：基本插入语法、批量插入、利用列默认值，以及使用 PostgreSQL 的 `RETURNING` 直接取回插入结果。

---

## 1. 基本 INSERT

基本语法：

```sql
INSERT INTO table_name (column1, column2)
VALUES (value1, value2);
```

例如，向 `users` 表插入一名用户：

```sql
INSERT INTO users (name, email)
VALUES ('foo', 'foo@example.com');
```

`INSERT INTO` 指定目标表及要写入的列，`VALUES` 按照列的顺序提供对应的值。显式写出列名，可以避免依赖表中列的排列顺序，也能让语句更容易理解和维护。

插入后，可以使用 `SELECT` 检查数据：

```sql
SELECT *
FROM users
ORDER BY id DESC
LIMIT 10;
```

---

## 2. 一次插入多行：减少网络往返

如果要插入多条记录，不必为每一行单独执行一次 `INSERT`。可以在同一条语句的 `VALUES` 后提供多组括号，每组括号代表一行数据：

```sql
INSERT INTO users (name, email)
VALUES
    ('foo',  'foo@example.com'),
    ('foo1', 'foo1@example.com'),
    ('foo2', 'foo2@example.com');
```

这是一条 SQL 语句，会插入三行数据。

与连续执行三条独立的 `INSERT` 相比，批量插入通常可以减少应用程序与数据库之间的网络往返次数：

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
    "rankSpacing": 60,
    "padding": 10
  }
}}%%
flowchart TB
    subgraph Separate["分别执行多条 INSERT"]
        direction TB
        
        App["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 20px;'>应用程序</div>"]:::box
        DB["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 24px;'>数据库</div>"]:::box
        
        App -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 10px; color:#0a3d91; font-size:13px;'>请求 1</div>"| DB
        DB -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 10px; color:#0a3d91; font-size:13px;'>响应 1</div>"| App
        
        App -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 10px; color:#0a3d91; font-size:13px;'>请求 2</div>"| DB
        DB -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 10px; color:#0a3d91; font-size:13px;'>响应 2</div>"| App
        
        App -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 10px; color:#0a3d91; font-size:13px;'>请求 3</div>"| DB
        DB -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 10px; color:#0a3d91; font-size:13px;'>响应 3</div>"| App
    end

    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    style Separate fill:#f4f6f9,stroke:#d1d5db,stroke-width:1.5px,color:#1e293b,font-size:16px,font-weight:bold
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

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
    "rankSpacing": 60,
    "padding": 10
  }
}}%%
flowchart TB
    subgraph Batch["一条批量 INSERT"]
        direction TB
        
        DB["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 24px;'>数据库</div>"]:::box
        App["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 20px;'>应用程序</div>"]:::box
        
        %% 先声明的在左，后声明的在右
        DB -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 10px; color:#0a3d91; font-size:13px;'>一次响应</div>"| App
        App -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 10px; color:#0a3d91; font-size:13px;'>一条请求：包含多行</div>"| DB
    end

    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    style Batch fill:#f4f6f9,stroke:#d1d5db,stroke-width:1.5px,color:#1e293b,font-size:16px,font-weight:bold
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

每次应用程序与数据库通信都存在网络延迟。应用程序和数据库之间的网络距离越远，往返延迟通常越高；多次独立请求会让这些延迟累积。因此，部署时通常应让应用服务与数据库位于相近的网络区域，并在需要插入多行时考虑批量写入。

批量插入的重点不是减少要写入的数据量，而是把多行数据放进同一条 SQL 语句，减少重复的请求与响应。

---

## 3. 让数据库填充默认值

插入记录时，不必为表中的每一列都提供值。对于省略的列，PostgreSQL 会使用该列定义的默认值。

如果没有定义默认值，则根据列的约束处理：允许 NULL 的列会使用 `NULL`，而没有默认值且声明为 `NOT NULL` 的列会导致插入失败。

例如，假设 `users` 表的定义为 `id` 配置了自动生成机制，并且 `created_at`、`updated_at` 配置了默认时间值，那么插入时只需要提供业务数据：

```sql
INSERT INTO users (name, email)
VALUES ('foo', 'foo@example.com');
```

数据库会为省略的列应用其默认值。开发者无需在每次插入时手动生成 ID 或重复填写默认时间。

这里的关键是：**默认值来自表结构定义，而不是 INSERT 自动猜测的。**

 如果 `updated_at` 只设置了插入时的默认值，它不会因此在每次 `UPDATE` 时自动改变。要实现更新时自动刷新，通常还需要由应用程序或数据库触发器处理。

---

## 4. RETURNING：在插入后直接取回数据

有时应用程序插入一条记录后，还需要取得数据库生成的 `id`，或者读取数据库填充的时间戳等字段。传统做法可能是先执行 `INSERT`，再执行一次 `SELECT` 查询刚插入的记录。

PostgreSQL 可以使用 `RETURNING` 在同一条 `INSERT` 语句中返回插入后的数据：

```sql
INSERT INTO users (name, email)
VALUES ('foo3', 'foo3@example.com')
RETURNING *;
```

`RETURNING *` 返回新插入记录的所有列，包括数据库自动生成或通过默认值填充的列。

如果只需要部分字段，可以明确指定列名：

```sql
INSERT INTO users (name, email)
VALUES ('foo3', 'foo3@example.com')
RETURNING id, email;
```

这样，数据库会在执行插入后直接返回 `id` 和 `email`，不需要再单独发送一条 `SELECT` 查询。

`RETURNING` 也适用于一次插入多行的情况：它会为插入的记录返回对应结果。

---

## 5. 本节要点

| 需求               | 做法                                     | 作用                             |
| ------------------ | ---------------------------------------- | -------------------------------- |
| 插入一条记录       | `INSERT INTO ... VALUES ...`             | 向表中添加一行                   |
| 一次插入多条记录   | 在 `VALUES` 后写多组值                   | 减少多次独立请求带来的网络往返   |
| 使用数据库生成的值 | 省略具有默认值的列                       | 由表结构中的默认值或生成机制填充 |
| 插入后立即取得结果 | `RETURNING *` 或 `RETURNING column_name` | 将插入与取回结果合并在一条语句中 |

```sql
-- 一个完整示例：批量插入，并返回新记录的 ID 和邮箱
INSERT INTO users (name, email)
VALUES
    ('foo1', 'foo1@example.com'),
    ('foo2', 'foo2@example.com'),
    ('foo3', 'foo3@example.com')
RETURNING id, email;
```

`INSERT` 负责写入数据；多行 `VALUES` 用于批量插入；默认值由表结构决定；`RETURNING` 则让应用程序在同一次数据库操作中取得写入结果。这些功能共同减少了重复工作和不必要的网络通信。