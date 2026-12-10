# PostgreSQL 基础数据类型与表结构设计指南

PostgreSQL 提供了大约 45 到 50 种内置数据类型。在实际建表时，我们并不需要一次性掌握所有类型，但必须为每列挑选最合适的类型。

这节课围绕数据库表结构设计（Schema Design）的三个基本原则，梳理了字符串、整数和小数这三类最常用基础数据类型的选型逻辑。

---

## 一、 表结构设计的三条基本原则

在决定某一列使用什么数据类型之前，讲师提出了贯穿整节课的三条衡量标准：

1. **小（Small）**：尽量选择能够容纳数据的最小类型。更小的列占用的磁盘空间和索引体积更紧凑，能直接提升 I/O 性能和查询效率。
2. **简单（Simple）**：在满足业务需求的前提下，选择语义直接、操作简单的类型，避免过度设计。
3. **诚实（Honest / Real）**：数据类型应当准确反映数据的真实特征和业务规则，让数据库在最底层拦截掉不符合现实规律的脏数据。

---

## 二、 字符串类型：TEXT 与 VARCHAR(n)

在字符串存储上，PostgreSQL 最常用的是 `TEXT` 和 `VARCHAR(n)`（`CHARACTER VARYING(n)` 的别名）。两者的底层存储机制在 PostgreSQL 中是完全一致的，但在语义和业务约束上各有分工。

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
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>需要存储字符串数据</div>"]:::box
    
    %% 虚线判断框
    B["<div style='text-align:center; line-height:1.4; font-weight:bold; padding:4px 16px;'>是否有明确的业务长度上限?</div>"]:::dashBox
    
    C["<div style='text-align:center; line-height:1.4; font-weight:bold;'>使用 TEXT</div>"]:::box
    D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>使用 VARCHAR(n)</div>"]:::box
    
    E["<div style='text-align:center; line-height:1.4; font-weight:bold;'>按实际内容占用空间，不浪费存储</div>"]:::box
    F["<div style='text-align:center; line-height:1.4; font-weight:bold;'>在数据库底层直接拒绝超长脏数据</div>"]:::box

    %% 连线关系
    A --> B
    
    %% 左侧分支
    B -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>否（如姓名、文章内容）</div>"| C
    C --> E
    
    %% 右侧分支
    B -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:13px;'>是（如州缩写、SKU 编码）</div>"| D
    D --> F

    %% 样式定义
    classDef box fill:#e8f1ff,stroke:#b5cbf5
```

---

### 1. 破除 MySQL 的惯性：优先使用 TEXT

很多从 MySQL 转过来的开发者，或者部分大语言模型生成的建表语句，习惯把姓名、邮箱等字段设为 `VARCHAR(255)`。

这是一个典型的 MySQL 历史习惯，在 PostgreSQL 中完全没有必要：

* **存储表现**：在 PostgreSQL 中，`TEXT` 类型并不会预先分配巨大的固定空间，它只占用实际存入字符串所需的空间（底层均采用变长数组 `varlena` 结构，单字段上限约为 1 GB）。
* **适用场景**：对于无法预知最大长度的文本数据（例如用户姓名 `name`、个人简介），直接使用 `TEXT` 是安全且标准的做法。

---

### 2. 何时使用 VARCHAR(n)：用类型表达业务规则

既然 `TEXT` 和 `VARCHAR(n)` 在存储和性能上没有差异，那 `VARCHAR(n)` 的价值就在于**“诚实”地表达业务限制**。

* **美国州名缩写**：明确规定只能是 2 个字符（如 `TX`、`NY`、`OK`），应当声明为 `VARCHAR(2)`。如果有人误填了完整的州名（如 `Texas`），数据库会直接报错拒绝写入。
* **商品 SKU 编码**：如果业务规则规定 SKU 最多 20 个字符，就声明为 `VARCHAR(20)`。这样当操作人员不小心按了两次粘贴、输入了 40 个字符时，数据库底层就能直接拦截这次错误，防止脏数据污染业务系统。

---

### 3. 工程实践补充

**避免使用 `CHAR(n)`**：在 PostgreSQL 中，定长字符类型 `CHAR(n)` 不仅会用空格填充不足的位数导致浪费存储，而且在性能上没有任何优势（甚至因为需要处理填充空格而更慢），日常建表应避免使用。

**DDL 变更权衡**：

- 如果某个字段的长度上限未来可能会频繁调整，使用 `VARCHAR(n)` 在后续修改长度时（尤其是改小长度）可能需要锁表校验；
- 此时也可以考虑使用 `TEXT` 配合 `CHECK (char_length(col) <= n)` 约束来替代，PostgreSQL 同样能保证同等的性能表现。

---

## 三、 整数类型：范围选择与符号限制

当需要存储没有小数部分的整数时，PostgreSQL 提供了三种核心类型，它们的主要区别在于存储空间大小和允许的数值范围：

| 数据类型                 | 存储空间 | 数值范围                                                 | 典型适用场景                       |
| :----------------------- | :------- | :------------------------------------------------------- | :--------------------------------- |
| **`SMALLINT`**           | 2 字节   | $-32,768$ 到 $+32,767$                                   | 年龄、商品评分（0-5 星）、状态码   |
| **`INTEGER` (或 `INT`)** | 4 字节   | 约 $-21$ 亿 到 $+21$ 亿（$-2^{31}$ 到 $2^{31}-1$）       | 登录次数、文章阅读量、常规业务计数 |
| **`BIGINT`**             | 8 字节   | 约 $-922$ 亿亿 到 $+922$ 亿亿（$-2^{63}$ 到 $2^{63}-1$） | 数据库主键 ID、海量流水号          |

讲师的选型取舍：

* **常规业务字段选“最小”**：比如用户年龄 `age`，用 `SMALLINT` 绰绰有余；用户登录次数 `login_count`，用 `INTEGER` 已经能覆盖 20 亿次，不需要盲目上 `BIGINT`。
* **主键 ID 选“最大”**：虽然原则上鼓励选小类型，但对于表的主键 `id`，讲师明确建议直接使用 `BIGINT`。主键一旦耗尽发生溢出（Overflow），在线修改表结构扩容的代价极高，用 `BIGINT` 可以一劳永逸地规避这个风险。

PostgreSQL 没有无符号整数（Unsigned），这是 PostgreSQL 与 MySQL 的另一个重要差异：**PostgreSQL 不支持 `UNSIGNED` 修饰符**，所有整数类型默认都是有符号的（允许存入负数）。

**工程解决方案**：如果业务上要求某个整数字段必须为非负数（例如年龄不能小于 0，库存不能为负），不能依赖数据类型本身，而必须显式添加 `CHECK` 约束：

```sql
age SMALLINT CHECK (age >= 0)
```

---

## 四、 小数类型：精确计算与浮点近似

处理带有小数部分的数值时，PostgreSQL 主要有两类选择：精确数值类型 `NUMERIC`（别名 `DECIMAL`）和浮点数类型 `REAL`（单精度，4 字节；另有双精度 `DOUBLE PRECISION`，8 字节）。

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
    "rankSpacing": 60
  }
}}%%
flowchart LR
    %% 节点定义
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>需要存储小数</div>"]:::box
    
    %% 虚线判断框
    B["<div style='text-align:center; line-height:1.4; font-weight:bold; padding:6px 16px;'>是否涉及金额或必须精确计算?</div>"]:::dashBox
    
    C["<div style='text-align:center; line-height:1.4; font-weight:bold;'>必须使用 NUMERIC(p, s)</div>"]:::box
    D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>可以使用 REAL /<br>DOUBLE PRECISION</div>"]:::box

    %% 连线关系
    A --> B
    
    %% 上下分支
    B -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:4px 14px; color:#0a3d91; font-size:13px;'>是<br>（如订单金额、税费）</div>"| C
    B -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:4px 14px; color:#0a3d91; font-size:13px;'>否<br>（如科学测量、坐标、传感器数据）</div>"| D

    %% 样式定义
    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    classDef dashBox fill:#f4f8ff,stroke:#9bc3f5,stroke-width:1.5px,stroke-dasharray: 4 4,color:#0a3d91,rx:10px,ry:10px
    
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

NUMERIC vs. REAL 的本质区别：

* **`REAL`（近似浮点数）**：遵循 IEEE 754 浮点数标准，计算速度快、占用空间小，但存在二进制浮点数精度丢失问题。最经典的例子就是在浮点数运算中，$0.1 + 0.2$ 的结果往往是 $0.30000000000000004$，而不是精确的 $0.3$。它适合科学计算、图形坐标或允许微小误差的统计指标。
* **`NUMERIC`（精确十进制数）**：按十进制位精确存储数字，完全避免浮点数舍入误差，确保 $0.1 + 0.2$ 严格等于 $0.3$。代价是存储空间稍大，且算术运算速度慢于整数和浮点数。

财务数据的铁律与精度定义：

* **严禁使用 `REAL` 存储金额**：讲师在课中特别强调，永远不要把钱（货币金额、账户余额、税费）放进 `REAL` 列中，否则一定会出现账目无法平账、等值判断失效的问题。涉及金额必须使用 `NUMERIC`。
* **声明精度 `NUMERIC(precision, scale)`**：
  * `precision`（精度）：整个数字允许的最大总位数（包括小数点左右两侧）。
  * `scale`（标度）：小数点右侧保留的小数位数。
  * **示例**：`NUMERIC(10, 2)` 表示总共最多存储 10 位数字，其中小数点后固定占 2 位，整数部分最多允许 $10 - 2 = 8$ 位（即最大可表示 $99,999,999.99$）。设计时应根据业务金额的上限来合理设定这两个参数。

---

## 五、 课中建表示例汇总

结合上述所有原则，我们可以完整审视课程中给出的建表语句，体会每个字段背后的设计意图：

```sql
-- 商品演示表：体现字符串的长度约束与默认选择
CREATE TABLE products_demo (
    id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY, -- 主键用 BIGINT 防止溢出
    name TEXT,                                              -- 名称长度不固定，直接用 TEXT
    sku VARCHAR(20)                                         -- 业务规定 SKU 最长 20 位，用 VARCHAR 守住底线
);

-- 用户演示表：体现整数类型的范围权衡
CREATE TABLE users_demo (
    id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    age SMALLINT,                                           -- 年龄范围极小，用 SMALLINT 节省空间
    login_count INTEGER                                     -- 登录次数用 INTEGER 足够覆盖日常量级
);

-- 订单金额表结构参考：体现精确小数与精度控制
CREATE TABLE orders_demo (
    id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    total_amount NUMERIC(10, 2),                            -- 金额必须用 NUMERIC，总长 10 位含 2 位小数
    tax_amount NUMERIC(10, 2)
);
```