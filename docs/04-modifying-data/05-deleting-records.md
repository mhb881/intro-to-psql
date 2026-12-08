# PostgreSQL — Deleting Records

删除操作会直接移除表中的记录，因此执行前必须确认目标数据。与 `UPDATE` 一样，最重要的安全习惯是：**先用 `SELECT` 验证条件，再执行 `DELETE`。**

## 1. DELETE：删除指定记录

基本语法：

```sql
DELETE FROM table_name
WHERE condition;
```

例如，删除 `id = 76` 的用户：

```sql
DELETE FROM users
WHERE id = 76;
```

`WHERE` 用于限定删除范围。**如果省略 `WHERE`，PostgreSQL 会删除表中的所有行**，但表本身及其结构仍然保留。

```sql
-- 危险：删除 users 表中的所有记录
DELETE FROM users;
```

---

## 2. 安全工作流：先 SELECT，再 DELETE

不要先写一条没有 `WHERE` 的 DELETE，再打算补上条件。应当先写出准备使用的筛选条件，并通过 SELECT 检查命中的记录。

```sql
-- 第一步：检查准备删除的记录
SELECT *
FROM users
WHERE id = 76;

-- 也可以先检查命中数量
SELECT COUNT(*)
FROM users
WHERE id = 76;

-- 第二步：确认结果符合预期后，再执行删除
DELETE FROM users
WHERE id = 76;
```

对于复杂条件，尤其要先检查实际命中的数据：

```sql
-- 先检查创建时间超过 30 天的用户
SELECT id, email, created_at
FROM users
WHERE created_at < NOW() - INTERVAL '30 days';

-- 确认删除范围后，再执行
DELETE FROM users
WHERE created_at < NOW() - INTERVAL '30 days';
```

可以将安全流程记为：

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
    %% 节点定义
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>编写筛选条件</div>"]:::box
    B["<div style='text-align:center; line-height:1.4; font-weight:bold;'>使用 SELECT 查询</div>"]:::box
    
    %% 虚线判断框
    C["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 16px;'>记录与数量是否符合预期？</div>"]:::dashBox
    
    E["<div style='text-align:center; line-height:1.4; font-weight:bold;'>执行 DELETE</div>"]:::box
    F["<div style='text-align:center; line-height:1.4; font-weight:bold;'>检查删除结果</div>"]:::box
    D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>修正 WHERE 条件</div>"]:::box

    %% 连线关系
    A --> B
    B --> C
    
    %% 先声明“是”的分支，使其排布在左侧
    C -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>是</div>"| E
    E --> F
    
    %% 后声明“否”的分支，使其排布在右侧
    C -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>否</div>"| D
    
    %% 右侧回环
    D --> B

    %% 样式定义
    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    classDef dashBox fill:#f4f8ff,stroke:#9bc3f5,stroke-width:1.5px,stroke-dasharray: 4 4,color:#0a3d91,rx:10px,ry:10px
    
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

这套流程对单行删除和批量删除都适用。即使条件看起来很简单，也不要省略检查步骤。

---

## 3. RETURNING：取回被删除的数据

PostgreSQL 支持在 `DELETE` 语句末尾使用 `RETURNING`，将被删除行的数据作为查询结果返回：

```sql
DELETE FROM users
WHERE id = 76
RETURNING *;
```

也可以只返回需要的字段：

```sql
DELETE FROM users
WHERE id = 76
RETURNING id, email;
```

`RETURNING` 常用于：

- 将删除结果返回给应用程序，避免再执行一次 SELECT。
- 记录删除日志或审计信息。
- 将被删除的数据传递给后续 SQL 操作，例如写入归档表。

`RETURNING` 返回的是本次实际删除的记录，它不会使删除变成可撤销操作，也不会代替备份或事务管理。

---

## 4. Soft Delete：软删除

**软删除（Soft Delete，也称 Tombstoning）**不会真正删除数据库记录，而是修改记录上的状态，表示它已被删除。

常见做法是在表中增加 `is_deleted` 字段：

```sql
-- 先确认目标记录
SELECT *
FROM users
WHERE id = 3;

-- 将记录标记为已删除
UPDATE users
SET is_deleted = TRUE
WHERE id = 3;
```

字段通常可以定义为：

```sql
is_deleted BOOLEAN NOT NULL DEFAULT FALSE
```

另一种常见设计是使用 `deleted_at TIMESTAMPTZ`：未删除时为 `NULL`，软删除时记录删除时间。相比布尔值，它还能保存删除发生的时间。

查询正常用户时，需要排除已软删除的记录：

```sql
SELECT *
FROM users
WHERE is_deleted = FALSE;
```

若使用 `deleted_at`，相应条件通常是：

```sql
SELECT *
FROM users
WHERE deleted_at IS NULL;
```

---

### 软删除的取舍

| 优点                                 | 代价与风险                                       |
| ------------------------------------ | ------------------------------------------------ |
| 可以恢复记录，适合撤销、回收站等需求 | 数据仍然保留，表和索引可能持续增长               |
| 可以保留删除状态及相关历史信息       | 查询必须排除已删除记录，否则可能把它们展示给用户 |
| 可以避免立即丢失业务数据             | 唯一约束、关联数据和统计查询都需要考虑软删除状态 |

软删除并不是简单地把 `DELETE` 全部替换成 `UPDATE`。应用程序需要统一处理过滤条件，可以通过 ORM 的全局查询作用域等机制减少遗漏，但仍应理解其底层行为。

此外，普通外键的 `ON DELETE CASCADE` 不会因为将 `is_deleted` 更新为 `TRUE` 而自动触发。软删除涉及关联记录时，需要在业务逻辑中明确如何处理。

---

## 5. 删除操作的工程注意事项

- **检查外键删除策略。** 删除父记录可能受到外键约束阻止，也可能因 `ON DELETE CASCADE` 导致关联记录一并删除。执行前应了解相关约束及影响范围。

- **批量删除先检查数量和样本。** 对复杂条件先执行 `SELECT COUNT(*)`，并查看部分目标记录；数量异常时不要继续执行。

- **高风险操作使用事务。** 可以在事务中执行删除、检查结果，再决定提交还是回滚：

  ```sql
  BEGIN;
  
  DELETE FROM users
  WHERE created_at < NOW() - INTERVAL '30 days'
  RETURNING id, email, created_at;
  
  -- 检查返回的记录，确认无误后：
  COMMIT;
  
  -- 如果结果不符合预期，则改为执行 ROLLBACK；
  -- COMMIT 和 ROLLBACK 二选一。
  ```

  事务必须在 `COMMIT` 前决定是否回滚；提交后不能再通过该事务撤销删除。

- **保持备份可用。** 备份是误删后的恢复手段，不应被当作跳过检查的理由。还应定期验证备份确实能够恢复。

---

## 总结

| 操作                   | 作用                           | 关键点                         |
| ---------------------- | ------------------------------ | ------------------------------ |
| `DELETE ... WHERE ...` | 永久删除符合条件的记录         | 省略 `WHERE` 会删除表中所有行  |
| `DELETE ... RETURNING` | 删除并返回被删除的数据         | 可用于响应、日志和归档         |
| Soft Delete            | 更新删除标记，而不立即移除记录 | 后续查询必须正确过滤已删除记录 |

**核心习惯：先 SELECT 检查目标数据，再 DELETE；涉及批量或高风险删除时，进一步使用事务、检查外键影响，并确保备份可恢复。**