# Modifying Data — Updating Data

`UPDATE` 用于修改表中已有记录。它可以更新一条记录，也可以一次更新多条记录。最需要警惕的是：**如果省略 `WHERE`，PostgreSQL 会更新表中的所有行。**

---

## 1. UPDATE 的基本语法与风险

```sql
UPDATE table_name
SET column_name = value
WHERE condition;
```

例如，将 `id = 1` 的用户邮箱修改为新的地址：

```sql
UPDATE users
SET email = 'yesenia@example.com'
WHERE id = 1;
```

`WHERE` 用于确定需要修改哪些记录。没有 `WHERE` 时，更新范围就是整张表：

```sql
-- 危险：会尝试将所有用户的邮箱改成同一个值
UPDATE users
SET email = 'yesenia@example.com';
```

即使某个字段有 `UNIQUE` 约束，导致这条语句因重复值而报错，也不能把约束当作安全措施。

没有正确筛选条件的更新仍然可能造成数据损坏；具体执行结果还取决于约束和事务行为。

---

## 2. 安全习惯：先 SELECT，再 UPDATE

执行 UPDATE 前，先用完全相同的筛选条件编写 SELECT，检查目标记录是否正确。

```sql
-- 第一步：先确认目标记录
SELECT *
FROM users
WHERE id = 1;

-- 第二步：确认无误后，再执行更新
UPDATE users
SET email = 'yesenia@example.com'
WHERE id = 1;
```

关键是让 SELECT 和 UPDATE 使用**同一个 `WHERE` 条件**。先检查实际命中的记录，再把查询改成更新操作。

这一习惯对于复杂条件尤其重要。例如，按创建时间和付费状态筛选过期账户：

```sql
-- 先检查将会被更新的用户
SELECT *
FROM users
WHERE created_at < NOW() - INTERVAL '30 days'
  AND is_paid = FALSE;

-- 确认结果符合预期后再更新
UPDATE users
SET expired = TRUE
WHERE created_at < NOW() - INTERVAL '30 days'
  AND is_paid = FALSE;
```

日期计算、多个布尔条件和组合筛选容易产生逻辑错误。检查 SELECT 返回的记录数量和具体内容，可以在修改数据之前发现问题。

例如，本来只打算更新一条记录，却查出几十万条，就应该先检查条件，而不是继续执行 UPDATE。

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
    "rankSpacing": 50,
    "padding": 10
  }
}}%%
flowchart TD
    %% 节点定义
    Check["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 20px;'>命中的记录符合预期吗？</div>"]:::dashBox
    Update["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 20px;'>保留相同的 WHERE<br>条件，改写为 UPDATE</div>"]:::box
    Exec["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 20px;'>执行更新</div>"]:::box
    
    Fix["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 20px;'>修正筛选条件，重新检查</div>"]:::box
    Confirm["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 20px;'>确定要修改的数据</div>"]:::box
    
    Write["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 20px;'>编写 SELECT 和 WHERE 条件</div>"]:::box
    Query["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 8px 20px;'>执行查询并检查结果</div>"]:::box

    %% 连线逻辑
    Check -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>是</div>"| Update
    Check -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>否</div>"| Fix
    
    Update --> Exec
    
    Fix --> Write
    Confirm --> Write
    
    Write --> Query
    %% 回环连线：用虚线或实线，Mermaid会自动在左侧寻路
    Query --> Check

    %% 样式定义
    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    classDef dashBox fill:#e8f1ff,stroke:#8ab4f8,stroke-width:1.5px,stroke-dasharray: 4 4,color:#0a3d91,rx:10px,ry:10px
    
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

即使更新条件看起来很简单，也应保持这个习惯，避免因疏忽而误更新整张表。

---

## 3. RETURNING：直接查看更新后的记录

PostgreSQL 支持在 `UPDATE` 语句末尾使用 `RETURNING`，将本次更新影响的记录返回给调用方，无须再单独执行 SELECT。

```sql
UPDATE users
SET name = 'Yesenia S.'
WHERE id = 1
RETURNING *;
```

`RETURNING *` 返回更新后的整行数据。也可以只返回需要的列：

```sql
UPDATE users
SET name = 'Yesenia S.'
WHERE id = 1
RETURNING id, name;
```

`RETURNING` 返回的是此次 UPDATE 实际更新的行，因此也能帮助确认更新结果。它不能代替执行前的筛选检查：应先用 SELECT 验证更新范围，再执行 UPDATE，并根据需要使用 RETURNING 查看结果。

---

## 4. 要点

- `UPDATE ... SET` 指定要修改的表和字段。
- `WHERE` 决定更新范围；省略它会更新表中的所有行。
- 执行更新前，先用相同的 `WHERE` 条件运行 SELECT，检查命中的记录和数量。
- 条件越复杂，越需要先验证；即使是简单更新，也应保持这一习惯。
- PostgreSQL 的 `RETURNING` 可以直接返回更新后的整行或指定列。