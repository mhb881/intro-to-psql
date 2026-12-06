# PostgreSQL — Returning Data

`RETURNING` 可以让 `INSERT`、`UPDATE`、`DELETE` 和 `MERGE` 在修改数据的同时，把受影响记录的数据返回给客户端，或交给同一条 SQL 语句中的其他操作使用。它既能减少额外查询，也能与 CTE 组合完成数据迁移等操作。

## 1. RETURNING：取回被修改的数据

`RETURNING` 可以放在数据修改语句的末尾，指定需要返回的列或表达式：

```sql
-- 插入后返回整行，包括数据库生成的 id、默认时间等
INSERT INTO current_employees (
    name,
    email,
    department,
    hire_date
)
VALUES (
    'Aaron',
    'aaron@example.com',
    'DB',
    '2026-12-06'
)
RETURNING *;

-- 只返回指定列
INSERT INTO users (name, email)
VALUES ('Aaron', 'aaron@example.com')
RETURNING id, email;
```

常见用途是获取数据库生成或计算的值，例如自增 ID、默认时间、生成列，以及触发器修改后的值。**这样不必再单独执行一次 `SELECT` 查询**。

`RETURNING` 也适用于 `UPDATE` 和 `DELETE`：

```sql
-- UPDATE 默认返回更新后的行
UPDATE products
SET price = price * 1.10
WHERE price <= 99.99
RETURNING name, price;

-- DELETE 返回被删除行在删除前的内容
DELETE FROM products
WHERE obsoletion_date < CURRENT_DATE
RETURNING *;
```

默认返回内容可以概括为：

| 操作     | RETURNING 默认可见的数据 |
| -------- | ------------------------ |
| `INSERT` | 插入后的行               |
| `UPDATE` | 更新后的行               |
| `DELETE` | 被删除行原来的内容       |

---

## 2. PostgreSQL 18：通过 OLD 和 NEW 同时获取修改前后的值

从 **PostgreSQL 18** 开始，`RETURNING` 可以引用 `OLD` 和 `NEW`，分别访问被修改行在操作前和操作后的值。它们是 PostgreSQL 提供的伪记录引用，并不是数据库中的真实表。

以更新员工邮箱为例：

```sql
UPDATE current_employees
SET email = 'aaronf@example.com'
WHERE id = 26
RETURNING
    id,
    old.email AS old_email,
    new.email AS new_email;
```

结果可以同时包含：

| id   | old_email         | new_email          |
| ---- | ----------------- | ------------------ |
| 26   | aaron@example.com | aaronf@example.com |

对于 `UPDATE`：

- `OLD.column`：更新前的列值。
- `NEW.column`：更新后的列值。
- 直接写 `column`，在 `UPDATE` 的 `RETURNING` 中默认也是更新后的值。

这使应用不必先查询旧值、再执行更新，就能得到修改前后的数据。常见用途包括：

- **审计记录**：记录某个字段从什么值变成了什么值。`RETURNING` 只负责返回数据；若要持久化审计日志，还需要将结果写入审计表或交由应用处理。
- **界面反馈**：向用户展示“邮箱已从 A 更新为 B”。
- **减少查询**：在一次更新请求中获取旧值和新值，减少应用与数据库之间的往返。

`OLD` / `NEW` 在不同操作中的典型含义：

| 操作     | OLD           | NEW           |
| -------- | ------------- | ------------- |
| `INSERT` | 通常为 `NULL` | 插入后的行    |
| `UPDATE` | 更新前的行    | 更新后的行    |
| `DELETE` | 被删除的行    | 通常为 `NULL` |

在 `INSERT ... ON CONFLICT DO UPDATE` 中，如果发生冲突并执行更新，`OLD` 可以包含冲突前已有记录的值，`NEW` 则对应更新后的值。

> **版本注意：** `RETURNING` 本身并不是 PostgreSQL 18 才有的功能；`OLD` / `NEW` 可在 `RETURNING` 中使用，是 PostgreSQL 18 新增的能力。较旧版本不能直接使用本节的 `old.column` / `new.column` 写法。

---

## 3. 将 RETURNING 与 CTE 结合：原子地归档数据

当当前数据和历史数据分别存放在不同表中时，可以使用**数据修改 CTE（Common Table Expression）**把记录从当前表迁移到归档表。

CTE 是通过 `WITH` 定义的、只在当前 SQL 语句中可引用的结果集。

数据修改语句也可以放进 CTE 中。

此时，**CTE 的 `RETURNING` 输出会成为后续主语句可以读取的数据**。

```sql
WITH archived AS (
    DELETE FROM current_employees
    WHERE id = 26
    RETURNING
        name,
        email,
        department
)
INSERT INTO former_employees (
    name,
    email,
    department
)
SELECT
    name,
    email,
    department
FROM archived;
```

这条语句完成以下操作：

1. `DELETE` 从 `current_employees` 中删除满足条件的记录。
2. `RETURNING` 把被删除记录的 `name`、`email` 和 `department` 返回给名为 `archived` 的 CTE。
3. 外层 `INSERT` 从 `archived` 读取这些值，并插入 `former_employees`。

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
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>执行一条 SQL 语句</div>"]:::box --> B["<div style='text-align:center; line-height:1.4; font-weight:bold;'>DELETE current_employees</div>"]:::box
    B --> C["<div style='text-align:center; line-height:1.4; font-weight:bold;'>RETURNING 被删除记录</div>"]:::box
    C --> D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>CTE: archived</div>"]:::box
    D --> E["<div style='text-align:center; line-height:1.4; font-weight:bold;'>INSERT INTO<br>former_employees</div>"]:::box
    E --> F["<div style='text-align:center; line-height:1.4; font-weight:bold;'>记录从当前表迁移到归档表</div>"]:::box

    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

这里的 `archived` 不是永久表，也不是必须先创建的临时表，它只是当前语句中可引用的 CTE 名称。真正让后续 `INSERT` 获取删除数据的是 `DELETE ... RETURNING` 的输出。

---

### 为什么这种写法可靠？

删除和插入都属于同一条 SQL 语句，因此不需要应用分别执行查询、删除和插入，也减少了应用与数据库之间的往返。更重要的是，**这条语句具有语句级原子性**：如果归档插入失败，整条语句不会只留下“源表已删除、归档表却没有数据”的半完成结果。

需要理解一个执行细节：

- PostgreSQL 不保证数据修改 CTE 与主语句之间按代码书写顺序逐步执行；
- 同一条语句中的数据修改子语句使用同一个快照。
- 它们之间应通过 `RETURNING` 传递数据，而不是依赖一个子语句直接观察另一个子语句对目标表产生的变化。

---

### 工程实践注意事项

- **明确列清单**：归档表与当前表的列结构可能不同，建议显式列出 `INSERT` 的目标列和 `SELECT` 的来源列，不要依赖 `SELECT *` 的列顺序。
- **确认是否保留原始 ID**：课程示例没有返回 `id`，因此归档表若有自己的默认 ID，可能会生成新的 ID。若需要保留原记录 ID，应在 `RETURNING`、`INSERT` 列清单和 `SELECT` 中都加入 `id`，并确认目标列的 identity、主键及唯一约束允许这样插入。
- **检查约束与关联关系**：归档表中的 `NOT NULL`、唯一约束、外键和触发器都可能影响插入是否成功。迁移前应确认这些约束符合归档数据的实际规则。
- **批量归档时谨慎编写条件**：将 `WHERE id = 26` 换成日期或状态条件时，应先用对应条件检查目标记录数量，避免误迁移。

---

## 4. 三类伪记录引用：EXCLUDED、OLD、NEW

它们都能让 SQL 访问某个操作过程中的行值，但适用场景不同：

| 引用       | 主要场景                           | 表示什么                                   |
| ---------- | ---------------------------------- | ------------------------------------------ |
| `EXCLUDED` | `INSERT ... ON CONFLICT DO UPDATE` | 本来准备插入、但因冲突没有直接插入的候选行 |
| `OLD`      | PostgreSQL 18 的 `RETURNING`       | 修改前的行值                               |
| `NEW`      | PostgreSQL 18 的 `RETURNING`       | 修改后的行值                               |

可以这样理解：`EXCLUDED` 关注“本次尝试插入但遇到冲突的数据”；`OLD` 和 `NEW` 关注“数据修改前后分别是什么”。

---

## 5. 本节重点

1. `INSERT`、`UPDATE`、`DELETE` 和 `MERGE` 都支持 `RETURNING`，可以直接取回被修改行的数据。
2. `RETURNING` 能获取数据库生成的值，也能避免为了读取修改结果而额外执行一次 `SELECT`。
3. PostgreSQL 18 起，`RETURNING` 可以使用 `OLD` 和 `NEW` 同时读取修改前后的值。
4. 数据修改 CTE 可以将 `DELETE ... RETURNING` 的结果交给外层 `INSERT`，在一条 SQL 语句中完成数据迁移。
5. 数据修改 CTE 之间不要依赖执行先后顺序；通过 `RETURNING` 传递数据。归档时还要明确列映射、ID 是否保留以及目标表约束。

## 参考资料

- [PostgreSQL 18 — Returning Data from Modified Rows](https://www.postgresql.org/docs/18/dml-returning.html)
- [PostgreSQL 18 — WITH Queries / Data-Modifying Statements](https://www.postgresql.org/docs/18/queries-with.html)
- [PostgreSQL 18 Release Notes](https://www.postgresql.org/docs/18/release-18.html)