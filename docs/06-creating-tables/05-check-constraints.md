# PostgreSQL 检查约束（Check Constraints）

本节讨论 PostgreSQL 如何通过约束保护数据完整性。核心思想是：**数据库约束描述一行数据允许处于什么状态，而不只是替某个表单验证输入。**

为了在技术栈的最底层筑牢防线，我们需要借助**检查约束（Check Constraints）**来“让不可能的状态变得不可能（Make impossible states impossible）”。

本节课程主要讲解如何在 PostgreSQL 中使用 `CHECK` 约束守住数据底线，以及如何在“数据库约束”与“应用层业务逻辑”之间划定清晰的职责边界。

---

## 0. 为什么要在数据库层做校验？

很多开发者会问：“我已经在后端应用代码里写了严格的表单校验，还有必要在数据库里加约束吗？”讲师给出的答案是**绝对有必要**。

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
    "nodeSpacing": 50,
    "rankSpacing": 50
  }
}}%%
flowchart TD
    %% 节点定义
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>数据写入请求</div>"]:::box
    
    %% 虚线判断框
    B["<div style='text-align:center; line-height:1.4; font-weight:bold; padding:4px 16px;'>来源渠道</div>"]:::dashBox
    
    C["<div style='text-align:center; line-height:1.4; font-weight:bold;'>应用层校验拦截</div>"]:::box
    D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>绕过应用层校验</div>"]:::box
    
    E["<div style='text-align:center; line-height:1.4; font-weight:bold;'>PostgreSQL 检查约束 CHECK</div>"]:::box
    F["<div style='text-align:center; line-height:1.4; font-weight:bold;'>成功落盘</div>"]:::box
    
    G["<div style='text-align:center; line-height:1.4; font-weight:bold;'>数据库直接报错拒绝，<br>防止脏数据污染</div>"]:::box

    %% 连线关系
    A --> B
    
    %% 分支胶囊标签
    B -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:4px 12px; color:#0a3d91; font-size:13px;'>常规业务 API</div>"| C
    B -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:4px 12px; color:#0a3d91; font-size:13px;'>后台管理系统 / 数据迁移脚本<br>/ 人工直连 SQL</div>"| D
    
    C --> E
    D --> E
    
    E -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:4px 12px; color:#0a3d91; font-size:13px;'>满足合理性边界</div>"| F
    E -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:4px 12px; color:#0a3d91; font-size:13px;'>违反规则</div>"| G

    %% 样式定义
    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    classDef dashBox fill:#f4f8ff,stroke:#9bc3f5,stroke-width:1.5px,stroke-dasharray: 4 4,color:#0a3d91,rx:10px,ry:10px
    
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

* **最后一道防线（Check of Last Resort）**：应用层校验固然能提供友好的前端错误提示，但数据往往不止一个入口。后台管理界面（Admin Panel）可能漏写校验、数据导入脚本可能出错，甚至有人会直接连上数据库修改线上数据。
* **显式失败优于静默污染**：一旦脏数据进入数据库，后续排查和修复的成本极高。在数据库层直接抛出错误拒绝写入，远比让非法数据悄悄混入系统要安全得多。

所以，**应用层**负责尽早反馈错误和处理复杂业务流程；**数据库层**则为所有写入入口设定共同底线。

无论数据来自 Web 应用、后台管理工具、脚本、迁移任务还是直接执行的 SQL，都必须遵守数据库约束。

---

## 1. 数据不变量与约束职责

假设商品表包含以下字段：

| 字段         | 含义     | 规则                                           |
| ------------ | -------- | ---------------------------------------------- |
| `name`       | 商品名称 | 必须填写                                       |
| `price`      | 正常价格 | 必须存在，不能为负数                           |
| `sale_price` | 促销价格 | 可以为空；填写后必须大于零，且不能高于正常价格 |

这些规则描述的是一条合法记录应始终满足的条件，称为**数据不变量（Data Invariants）**。它们不依赖某一次提交操作，而是定义数据库中哪些状态可以存在。

应用层和数据库层承担不同职责：

| 层次     | 主要职责                                                   |
| -------- | ---------------------------------------------------------- |
| 应用层   | 尽早发现问题，给用户清楚的提示，执行复杂且会变化的业务流程 |
| 数据库层 | 无论写入来自哪里，都拒绝违反稳定数据规则的记录             |

因此，应用层验证和数据库约束应当同时存在。前者改善交互体验，后者保证数据完整性。

---

## 2. `CHECK` 的判断规则

`CHECK` 后面跟一个布尔表达式，用于限制字段值或当前行中多个字段的组合。插入或更新记录时，PostgreSQL 会检查这个表达式。

例如，商品可以免费，但价格不能为负数：

```sql
CREATE TABLE products_demo (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name TEXT NOT NULL,
    price NUMERIC(10, 2) NOT NULL CHECK (price >= 0)
);
```

尝试插入负价格会失败：

```sql
INSERT INTO products_demo (name, price)
VALUES ('foo', -10);
```

---

### `CHECK` 只拒绝 `FALSE`

容易产生的误解是：只有表达式结果为 `TRUE` 才能通过。PostgreSQL 的实际规则是：

| 表达式结果     | 是否通过 CHECK |
| -------------- | -------------- |
| `TRUE`         | 通过           |
| `FALSE`        | 拒绝           |
| `NULL`（未知） | 通过           |

SQL 使用三值逻辑。比较表达式中只要涉及 `NULL`，通常就会得到 `NULL`，而不是 `TRUE` 或 `FALSE`：

```sql
SELECT NULL >= 0;
-- 结果为 NULL
```

所以，下面的定义允许 `price` 为 `NULL`：

```sql
CREATE TABLE product_example (
    price NUMERIC(10, 2) CHECK (price >= 0)
);
```

如果价格必须填写，就要把必填规则和取值范围分别声明：

```sql
price NUMERIC(10, 2) NOT NULL CHECK (price >= 0)
```

可以这样记忆：

- `NOT NULL`：值是否必须存在。
- `CHECK`：值存在时，是否满足指定条件。

不要指望 `CHECK` 自动承担非空验证。PostgreSQL 官方文档明确说明，`CHECK` 表达式结果为真或空值时均视为满足约束。

---

## 3. 商品促销价格示例

商品表还可以有一个可选的促销价格。假设规则是：没有促销时 `sale_price` 为 `NULL`；有促销时，价格必须大于零，而且不能高于正常价格。

```sql
CREATE TABLE products_demo (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name TEXT NOT NULL,
    price NUMERIC(10, 2) NOT NULL CHECK (price >= 0),
    sale_price NUMERIC(10, 2) CHECK (sale_price > 0),
    CONSTRAINT sale_price_must_be_lower CHECK (
        sale_price IS NULL
        OR sale_price <= price
    )
);
```

这里有两条不同的检查规则：

- 列级 `CHECK (sale_price > 0)`：促销价格一旦填写，就必须大于零。由于没有声明 `NOT NULL`，不促销时可以不填写。
- 表级 `CHECK`：允许没有促销价；如果有促销价，则必须小于或等于正常价格。

下面的记录会因为促销价格高于正常价格而被拒绝：

```sql
INSERT INTO products_demo (name, price, sale_price)
VALUES ('bar', 10, 11);
```

---

### 规则组合的结果

假设 `price` 已经声明为 `NOT NULL`，各类输入的结果如下：

| 正常价格 | 促销价格 | 结果 | 原因                    |
| -------- | -------- | ---- | ----------------------- |
| 10       | `NULL`   | 通过 | 没有促销价              |
| 10       | 8        | 通过 | 大于零且低于正常价格    |
| 10       | 10       | 通过 | 使用 `<=`，允许两者相等 |
| 10       | 11       | 拒绝 | 促销价格高于正常价格    |
| 10       | 0        | 拒绝 | 违反 `sale_price > 0`   |
| 0        | 1        | 拒绝 | 促销价格高于正常价格    |

这里也能看出，约束名称和表达式必须一致。名称 `sale_price_must_be_lower` 容易让人理解为“必须严格低于”，但表达式 `sale_price <= price` 实际允许相等。应根据业务规则二选一：

- 如果允许相等，保留 `<=`，并把名称改为 `sale_price_not_above_price`。
- 如果必须严格打折，改用 `<`，名称可以是 `sale_price_below_price`。

约束名称会出现在错误信息中，也是其他开发者理解业务规则的一部分。

---

### `IS NULL OR` 是否必须写？

在 `price NOT NULL` 的前提下，且已有 `CHECK (sale_price > 0)`，下面两种表级检查对是否通过的结果相同：

```sql
CHECK (sale_price IS NULL OR sale_price <= price)
CHECK (sale_price <= price)
```

当 `sale_price` 为 `NULL` 时，`sale_price <= price` 的结果也是 `NULL`，而 `CHECK` 会接受 `NULL`。所以，第一种写法在这个例子中并非通过性所必需。

不过，显式写出 `sale_price IS NULL OR ...` 更清楚地表达了业务意图：没有促销价是允许的。它让约束更容易被阅读和维护。

另一个规则组合的结果是：当正常价格为零时，不可能存在同时满足 `sale_price > 0` 和 `sale_price <= price` 的促销价格。这未必是错误，但说明设计约束时需要检查多条规则叠加后的效果。

---

## 4. `NUMERIC` 的边界：`NaN` 与舍入

价格字段常使用 `NUMERIC(10, 2)`。除了普通十进制数，PostgreSQL 的 `numeric` 类型还支持特殊值 `NaN`。这会影响单纯依赖 `price >= 0` 的价格约束。

### `NaN` 会通过 `price >= 0`

PostgreSQL 为了让数值可以排序并用于树形索引，将 `numeric` 的 `NaN` 视为等于另一个 `NaN`，并且大于所有普通数值。因此：

```sql
SELECT 'NaN'::numeric >= 0;
-- 结果为 TRUE
```

单独使用下面的约束不能排除 `NaN`：

```sql
CHECK (price >= 0)
```

如果业务要求价格必须是普通数值，可以同时排除 `NaN`：

```sql
CHECK (
    price >= 0
    AND price <> 'NaN'::numeric
)
```

这是额外的业务边界，不是所有系统都必须添加；是否需要取决于写入途径和数据风险。

PostgreSQL 18 文档还说明，**无限值**只能存入未指定精度的 `numeric` 列，因为它们超过任何有限精度范围；`NaN` 则仍可存入带精度的 `NUMERIC(10, 2)` 列。

---

### `NUMERIC(10, 2)` 会先舍入输入值

`NUMERIC(10, 2)` 表示总精度为 10 位、小数标度为 2 位。输入的小数位数超过两位时，PostgreSQL 会先按目标标度舍入，再检查整数部分是否超出精度范围。

例如，`-0.001` 写入 `NUMERIC(10, 2)` 时会舍入到两位小数，得到数值零。因此，随后执行的 `CHECK (price >= 0)` 会看到舍入后的零值，而不是原始的 `-0.001`。

这会产生一个重要区别：

- 如果规则是“最终存储的价格不能为负”，`CHECK (price >= 0)` 表达的是这个要求。
- 如果规则是“用户原始输入只要略小于零就必须拒绝”，还需要在输入被目标类型舍入之前验证原始值。

数据库约束检查的是类型转换后、准备存储的值，不一定保留用户输入的全部细节。

---

### 更明确的商品价格约束

如果业务决定拒绝负数和 `NaN`，同时允许没有促销价、且允许促销价等于原价，可以写成：

```sql
CREATE TABLE products (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name TEXT NOT NULL,
    price NUMERIC(10, 2) NOT NULL,
    sale_price NUMERIC(10, 2),

    CONSTRAINT products_price_valid
        CHECK (
            price >= 0
            AND price <> 'NaN'::numeric
        ),

    CONSTRAINT products_sale_price_valid
        CHECK (
            sale_price IS NULL
            OR (
                sale_price > 0
                AND sale_price <> 'NaN'::numeric
                AND sale_price <= price
            )
        )
);
```

这只是当前业务假设下的一种定义。是否允许促销价为零、是否允许促销价等于原价，以及是否需要排除特殊数值，都应由实际业务规则决定。

---

## 5. 列级与表级：重点是表达范围，而不是保护力度

**列级约束（单列规则）**：当校验规则只涉及当前这一列的值时，可以直接跟在字段类型定义后面。

单列规则通常写在列旁边：

```sql
price NUMERIC(10, 2)
    NOT NULL
    CHECK (price >= 0)
```

**表级约束（跨列联动规则）**：当校验逻辑需要比较同一行中**两个或多个字段之间的关系**时，就必须使用表级约束，写在所有列定义之后。

多列关系通常写成表级约束：

```sql
CONSTRAINT products_sale_price_not_above_price
CHECK (sale_price IS NULL OR sale_price <= price)
```

可以这样理解：

- 列级 CHECK：这个字段自身是否合理？
- 表级 CHECK：这一行中的字段组合是否合理？

例如：

```sql
CHECK (end_date >= start_date)
```

表达的是两个字段之间的关系。

但要注意，这里的“表级”是**约束在表定义中的书写位置**，并不意味着它适合检查整张表里的其他记录。

另外，如果两个日期都必须存在，仍需要分别声明：

```sql
start_date DATE NOT NULL,
end_date   DATE NOT NULL,

CONSTRAINT end_date_not_before_start
    CHECK (end_date >= start_date)
```

否则，只要其中一个日期是 `NULL`，比较结果可能是 `NULL`，`CHECK` 就不会拒绝。

---

### 5.1 为什么 `CHECK` 不适合跨行、跨表规则？

`CHECK` 适合回答：“当前这一行是否合法？”

它不适合回答：“这条记录与其他记录组合起来是否合法？”

原因在于：即使插入当前行时检查通过，**其他行稍后也可能发生变化**。数据库不会因为别的行发生变化，就自动重新检查所有相关行。PostgreSQL 官方明确不支持用 `CHECK` 保证依赖其他行或其他表的数据一致性。

根据业务**选择正确的约束工具**：

| 规则                         | 通常使用             |
| ---------------------------- | -------------------- |
| 价格不能为负                 | `CHECK`              |
| 邮箱必须填写                 | `NOT NULL`           |
| 用户名不能重复               | `UNIQUE`             |
| 订单引用的商品必须存在       | `FOREIGN KEY`        |
| 只有符合某条件的记录不能重复 | 部分唯一索引         |
| 时间范围不能重叠等排斥关系   | 视场景考虑 `EXCLUDE` |

---

### 5.1 例子：每个部门最多一位经理

假如果表中每个人都有一个 `is_manager` 标记，要求每个部门**最多一个经理**，仅仅给 `department_id` 加普通 `UNIQUE` 不行：那会导致每个部门只能有一条员工记录。

可以使用**部分唯一索引（Partial Unique Index）**，只对经理记录实施唯一性：

```sql
CREATE TABLE employees (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    department_id BIGINT NOT NULL,
    name TEXT NOT NULL,
    is_manager BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE UNIQUE INDEX employees_one_manager_per_department
ON employees (department_id)
WHERE is_manager;
```

- `CREATE UNIQUE INDEX`：创建唯一索引
- `ON employees (department_id)`：索引键是部门 ID
- `WHERE is_manager`：**只对 `is_manager = true` 的行生效**；普通员工（`is_manager = false`）不受这个唯一约束限制，同一个部门可以有无数普通员工。

它只对 `is_manager = TRUE` 的记录实施唯一性，因此同一个部门可以有许多普通员工，但最多只有一位经理。下面是例子。

允许：

```sql
INSERT INTO employees (department_id, name, is_manager)
VALUES (1, 'Alice', true);

INSERT INTO employees (department_id, name, is_manager)
VALUES (1, 'Bob', false);
```

拒绝（违反这个索引）：

```sql
INSERT INTO employees (department_id, name, is_manager)
VALUES (1, 'Charlie', true);
```

注意：这保证的是“**最多一位**”，不是“**必须有一位**”。后者还需要不同的数据模型或其他机制。PostgreSQL 官方也指出，只覆盖部分行的唯一性限制应使用部分唯一索引。

---

## 6. 核心设计哲学：约束应该保持稳定

> 守住合理边界（Bounds of Reasonableness）

既然数据库约束这么好用，是不是应该把所有业务规则都塞进数据库里？

讲师对此提出了明确的警告与权衡标准：**只用 `CHECK` 约束去拦截绝对不合理的脏数据，把复杂多变的业务逻辑留给应用层，而不是把所有业务逻辑都塞进约束。**

适合放在数据库中的规则包括：

- 商品价格不能为负。
- 评分必须在 1 到 10 之间。
- 年龄必须处于业务允许的范围，例如 0 到 120。
- 结束日期不能早于开始日期。
- 邮箱字段可做简单检查，例如至少包含 `@`。

下面这种日期规则比较稳定：

```sql
CHECK (end_date >= start_date)
```

但如果结束日期必须晚于开始日期至少三天，同时还要考虑周末和不同国家的公共假期，讲师建议把这部分复杂规则放在应用层处理。

---

### 6.1 为什么不应依赖当前时间？

例如：

```sql
CHECK (end_date >= CURRENT_DATE)
```

假设今天是 12 月 10 日，一条结束日期为 12 月 11 日的记录通过检查。

到了 12 月 12 日，这一行并没有被修改，但条件已经变成假。数据库不会因为时间流逝而自动重新检查所有旧行。

问题不在于这条表达式看起来是否合理，而在于：**它描述的是一个会随着外部时间流逝而变化的状态，而不是仅由当前行决定的稳定不变量**。

对比：

```sql
CHECK (end_date >= start_date)
```

只要这一行的两个日期不变，结果就不会因为日历变化而变化，更适合作为 `CHECK`。`CHECK` 的条件应当对相同输入行始终得到相同结果。

PostgreSQL 假定约束表达式具有不可变性（Immutable），只在插入或更新行时检查，而不会持续监控外部状态。

同样，如果 `CHECK` 调用了自定义函数，而后来修改了函数的行为，已有行也不会自动重新验证。官方建议在这类函数定义发生变化时，删除并重新添加相关约束，让数据库重新检查所有行。

---

### 邮箱检查只是基本筛选

课程使用了一个简单规则：

```sql
CREATE TABLE users_demo (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email TEXT CHECK (email LIKE '%@%')
);
```

它只能检查字符串是否包含 `@`，不能证明邮箱真实存在，也不能完整验证 RFC 定义的地址语法。

讲师认为，**验证邮箱是否可用，应向该地址发送验证邮件，并要求用户点击其中的链接**。

正则表达式或简单的字符串规则只能做初步筛选。

如果邮箱必须填写，还应加上 `NOT NULL`：

```sql
email TEXT NOT NULL CHECK (email LIKE '%@%')
```

---

## 7. 给已有大表添加约束：注意历史数据和锁

给已有数据的表添加约束时，PostgreSQL 通常需要扫描历史记录，确认它们都满足新规则。如果表很大，这次扫描可能耗时较长，并影响并发更新。

可以使用 `NOT VALID` 分阶段添加检查约束：

```sql
ALTER TABLE products
ADD CONSTRAINT products_price_nonnegative
CHECK (price >= 0)
NOT VALID;
```

这个操作会跳过添加约束时对历史记录的完整扫描，但约束仍会应用于之后的插入和更新。已有的违规数据可以暂时保留，后续再查找并修复：

```sql
SELECT id, price
FROM products
WHERE price < 0;
```

修复历史数据后，再验证约束：

```sql
ALTER TABLE products
VALIDATE CONSTRAINT products_price_nonnegative;
```

需要记住：

- `NOT VALID` 不等于关闭约束。
- 它是“先跳过对已有数据的完整验证，新写入仍受约束”。验证失败时，需要修复旧数据后再次验证。
- `VALIDATE CONSTRAINT` 会扫描表中已有记录，确认它们都满足约束。
- 这不是完全无锁操作。PostgreSQL 18 中，添加普通表约束通常需要 `ACCESS EXCLUSIVE` 锁；`NOT VALID` 的价值在于跳过添加时可能耗时的扫描。验证阶段使用较弱的 `SHARE UPDATE EXCLUSIVE` 锁，允许并发更新继续进行。

对于大表，上线前仍应评估锁等待、历史数据修复时间和验证扫描对系统负载的影响。

---

## 8. CHECK 约束的执行过程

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
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>应用层验证</div>"]:::box
    B["<div style='text-align:center; line-height:1.4; font-weight:bold;'>执行 INSERT 或 UPDATE</div>"]:::box
    C["<div style='text-align:center; line-height:1.4; font-weight:bold;'>数据转换为目标列类型</div>"]:::box
    D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>PostgreSQL 检查约束</div>"]:::box
    
    %% 虚线判断框
    E["<div style='text-align:center; line-height:1.4; font-weight:bold; padding:4px 16px;'>CHECK 结果</div>"]:::dashBox
    
    F["<div style='text-align:center; line-height:1.4; font-weight:bold;'>该 CHECK 通过</div>"]:::box
    G["<div style='text-align:center; line-height:1.4; font-weight:bold;'>报错并拒绝写入</div>"]:::box

    %% 连线关系
    A --> B
    B --> C
    C --> D
    D --> E
    
    %% 分支胶囊标签
    E -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>TRUE 或 NULL</div>"| F
    E -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>FALSE</div>"| G

    %% 样式定义
    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    classDef dashBox fill:#f4f8ff,stroke:#9bc3f5,stroke-width:1.5px,stroke-dasharray: 4 4,color:#0a3d91,rx:10px,ry:10px
    
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

应用层验证负责尽早向用户反馈问题。

数据库约束则确保所有写入入口遵守数据规则。

类型转换也很重要：例如 `NUMERIC(10, 2)` 会先按两位小数舍入，约束检查的是转换后的值。

---

## 9. 本节要点与讲师建议

1. **把稳定的数据不变量放在数据库层。** 应用层验证仍然需要保留，但数据库约束可以防止绕过应用逻辑的写入破坏数据。
2. **使用列级或表级 CHECK 表达当前行的规则。** 单列检查价格范围，多列检查促销价与正常价格、结束日期与开始日期的关系。
3. **CHECK 只拒绝 FALSE。** 表达式为 TRUE 或 NULL 都会通过；必填字段必须另外声明 NOT NULL。
4. **为重要约束取清楚的名称。** 名称应与表达式表达的实际规则一致，便于理解错误日志和维护表结构。
5. **不要用 CHECK 实现跨行、跨表规则。** 根据规则选择 UNIQUE、部分唯一索引、FOREIGN KEY 或 EXCLUDE。
6. **把复杂、易变化的业务逻辑留在应用层。** 数据库约束应关注稳定、合理的边界。
7. **留意数值特殊值和类型舍入。** NUMERIC 支持 NaN，带标度的数值列会先舍入输入，再执行约束检查。
8. **大表添加约束时考虑 NOT VALID。** 先保护新写入，再修复和验证历史数据；但要记住添加和验证阶段仍会获取锁。

---

## 参考资料

- [PostgreSQL 18 — Check Constraints](https://www.postgresql.org/docs/18/ddl-constraints.html#DDL-CONSTRAINTS-CHECK-CONSTRAINTS)
- [PostgreSQL 18 — Numeric Types](https://www.postgresql.org/docs/18/datatype-numeric.html)
- [PostgreSQL 18 — Partial Indexes](https://www.postgresql.org/docs/18/indexes-partial.html)
- [PostgreSQL 18 — ALTER TABLE](https://www.postgresql.org/docs/18/sql-altertable.html)
- [PostgreSQL 18 — CREATE TABLE](https://www.postgresql.org/docs/18/sql-createtable.html)

