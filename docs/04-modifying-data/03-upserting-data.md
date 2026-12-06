# PostgreSQL — Upserting Data

`UPSERT` 是 **INSERT + UPDATE**：尝试插入一条记录；如果指定的唯一键发生冲突，就按照设定更新已有记录，或忽略本次插入。

PostgreSQL 使用 `INSERT ... ON CONFLICT` 实现这一操作。

---

## 1. 为什么需要 UPSERT

假设用户偏好存储在 `user_preferences` 表中，每个用户最多有一条偏好记录。用户修改主题时，应用程序可能不知道这条记录是否已经存在。

一种常见但不理想的做法是先查询，再由应用程序决定插入还是更新：

```sql
-- 先检查记录是否存在
SELECT *
FROM user_preferences
WHERE user_id = 1;

-- 假设记录存在，再执行更新
UPDATE user_preferences
SET theme = 'dark'
WHERE user_id = 1;

-- 如果记录不存在，则改为执行 INSERT
```

这种做法有两个问题：

1. **额外的网络往返**：查询和写入是两个独立的数据库请求。应用与数据库之间每次通信都存在网络延迟。
2. **竞态条件（Race Condition）**：查询结束后、写入开始前，其他事务可能修改了同一条记录。例如，两个请求同时查询到记录不存在，随后都尝试插入，就可能发生唯一键冲突。

可以把这个问题理解为：应用程序先读取状态，再根据读取结果采取行动；但读取结果在采取行动之前可能已经过时。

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
    "padding": 15
  }
}}%%
flowchart TD
    subgraph NEW["使用 UPSERT"]
        direction TB
        
        E["<div style='text-align:center; line-height:1.4; font-weight:bold;'>INSERT ... ON CONFLICT</div>"]:::box
        F["<div style='text-align:center; line-height:1.4; font-weight:bold;'>数据库处理冲突</div>"]:::box
        G["<div style='text-align:center; line-height:1.4; font-weight:bold;'>插入新记录或更新已有记录</div>"]:::box
        
        E --> F
        F --> G
    end

    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    style NEW fill:#f4f6f9,stroke:#d1d5db,stroke-width:1.5px,color:#1e293b,font-size:16px,font-weight:bold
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
    "rankSpacing": 50
  }
}}%%
flowchart TD
    subgraph OLD["应用程序先检查，再写入"]
        direction TB
        
        A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>SELECT: 记录是否存在？</div>"]:::box
        B["<div style='text-align:center; line-height:1.4; font-weight:bold;'>应用程序判断</div>"]:::box
        C["<div style='text-align:center; line-height:1.4; font-weight:bold;'>UPDATE</div>"]:::box
        D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>INSERT</div>"]:::box
        
        A --> B
        B -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 8px; color:#0a3d91; font-size:13px;'>存在</div>"| C
        B -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 8px; color:#0a3d91; font-size:13px;'>不存在</div>"| D
    end

    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    style OLD fill:#f4f6f9,stroke:#d1d5db,stroke-width:1.5px,color:#1e293b,font-size:16px,font-weight:bold
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

使用 UPSERT，可以把“尝试插入”和“发生冲突时如何处理”交给数据库在一条 SQL 语句中完成，减少应用与数据库之间的往返，并避免应用层先查询再写入所产生的检查—执行间隙。

---

## 2. ON CONFLICT：冲突时更新已有记录

以用户偏好为例：`user_id` 标识用户，并且具有唯一约束，保证同一个用户最多只有一条偏好记录。

```sql
INSERT INTO user_preferences (
    user_id,
    theme,
    notifications_enabled
)
VALUES (1, 'dark', true)
ON CONFLICT (user_id) DO UPDATE
SET
    theme = EXCLUDED.theme,
    notifications_enabled = EXCLUDED.notifications_enabled,
    updated_at = now();
```

执行逻辑：

- 如果 `user_id = 1` 尚不存在，就插入这条新记录。
- 如果 `user_id = 1` 已存在，就更新冲突记录的主题、通知设置和更新时间。

这里有两个关键概念：

**`ON CONFLICT (user_id)`：指定冲突目标。** PostgreSQL 根据 `user_id` 对应的唯一约束或唯一索引判断是否发生冲突。

- 冲突目标**必须有相应的唯一性约束支持**
- 普通索引不足以定义这种唯一冲突。

**`EXCLUDED`：表示本次尝试插入但因冲突而未插入的那一行。** 在 `DO UPDATE` 中，可以通过它读取本次提交的新值。

例如：

```sql
SET theme = EXCLUDED.theme
```

意思是：将已有记录的 `theme` 更新为本次准备插入的 `theme`。

可以用下面的方式区分两种数据：

| 表达式                   | 含义                         |
| ------------------------ | ---------------------------- |
| `user_preferences.theme` | 数据库中冲突记录原本的主题值 |
| `EXCLUDED.theme`         | 本次 INSERT 提供的新主题值   |

`EXCLUDED` 不是实际存在的表，而是 PostgreSQL 在 `ON CONFLICT DO UPDATE` 中提供的特殊引用。

---

## 3. 冲突时的其他处理方式

并不是每次发生冲突都要覆盖旧数据。根据业务需求，可以选择不同策略。

### 保留原记录：DO NOTHING

如果目标只是确保记录存在，而已有记录应保持不变，可以使用 `DO NOTHING`：

```sql
INSERT INTO user_preferences (
    user_id,
    theme,
    notifications_enabled
)
VALUES (1, 'light', true)
ON CONFLICT (user_id) DO NOTHING;
```

- 用户没有偏好记录：插入默认偏好。
- 用户已经有偏好记录：忽略本次插入，不修改已有记录。

这适合初始化默认数据、确保某条唯一记录存在等场景。

不要为了“保持原值”而写成下面这样：

```sql
ON CONFLICT (user_id) DO UPDATE
SET
    theme = user_preferences.theme,
    notifications_enabled = user_preferences.notifications_enabled;
```

它虽然把字段赋值为当前值，但仍然执行 `UPDATE`。这与 `DO NOTHING` 不完全相同：更新操作可能触发 UPDATE 触发器、产生写入开销，并影响行的更新时间或其他由数据库维护的状态。真正不需要修改时，应使用 `DO NOTHING`。

---

### 基于已有值计算：递增计数器

`DO UPDATE` 不一定要使用 `EXCLUDED`。发生冲突时，也可以基于数据库中已有记录的值进行计算。

例如，统计文章浏览次数：第一次浏览时插入 `views = 1`；之后每次浏览都将现有计数加一。

```sql
INSERT INTO analytics (slug, views)
VALUES ('foo-bar-baz', 1)
ON CONFLICT (slug) DO UPDATE
SET views = analytics.views + 1;
```

假设 `analytics.slug` 有唯一约束：

- 如果该文章还没有统计记录，就插入一行，浏览次数为 `1`。
- 如果该文章已经有统计记录，就将已有的 `views` 加一。

这里的 `analytics.views` 指冲突行当前存储的值，而不是本次准备插入的值。这个例子展示了 UPSERT 不仅能覆盖数据，也能在冲突时执行基于现有值的更新。

---

## 4. 使用 UPSERT 时需要注意

- **先设计唯一约束。** `ON CONFLICT (user_id)` 依赖 `user_id` 对应的唯一约束或唯一索引。没有唯一性规则，数据库就无法按该字段识别重复记录。
- **选择正确的冲突目标。** 冲突目标决定哪些重复情况需要触发处理逻辑；它应与业务上“一条记录”的唯一标识一致。
- **明确数据覆盖策略。** `EXCLUDED.column` 使用本次提交的新值；`table.column` 可以引用数据库中已有冲突行的值；`DO NOTHING` 则完全忽略冲突。
- **UPSERT 不等于通用事务。** 它解决的是指定唯一冲突下的插入或更新问题。其他约束错误、多个语句组成的业务流程，以及更广泛的并发一致性要求，仍可能需要事务和额外设计。

PostgreSQL 的 `INSERT ... ON CONFLICT DO UPDATE` 为冲突处理提供原子的插入或更新结果：在并发请求争用同一个唯一键时，数据库负责协调该冲突，而不需要应用程序先执行一次 SELECT 再决定写入操作。

---

## 核心语法速查

```sql
-- 冲突时使用本次准备插入的新值更新
INSERT INTO table_name (key, value)
VALUES (1, 'new value')
ON CONFLICT (key) DO UPDATE
SET value = EXCLUDED.value;

-- 冲突时不做任何修改
INSERT INTO table_name (key, value)
VALUES (1, 'default value')
ON CONFLICT (key) DO NOTHING;

-- 冲突时基于已有值计算
INSERT INTO analytics (slug, views)
VALUES ('article-slug', 1)
ON CONFLICT (slug) DO UPDATE
SET views = analytics.views + 1;
```

**记忆要点：** UPSERT 用一条 SQL 处理“没有记录就插入、有记录就按规则处理冲突”。掌握 `ON CONFLICT`、`EXCLUDED`、`DO UPDATE` 和 `DO NOTHING`，并确保冲突目标具有正确的唯一约束。