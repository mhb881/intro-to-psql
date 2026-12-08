# PostgreSQL — Vacuuming

`VACUUM` 是 PostgreSQL 的例行维护操作，主要负责清理不再需要的旧行版本、回收表内可复用的空间，并维护 MVCC 所需的可见性信息。理解它的关键是先理解 PostgreSQL 如何保存数据版本。

## 1. 为什么需要 VACUUM：MVCC 与 Dead Tuples

PostgreSQL 使用 **MVCC（Multi-Version Concurrency Control，多版本并发控制）** 管理并发事务。每个事务根据自己的数据快照读取记录，因此读取操作通常不必与写入操作互相阻塞。

当一行数据被 `UPDATE` 或 `DELETE` 时，PostgreSQL 不会立即覆盖或物理移除旧版本：

- `UPDATE`：写入该行的新版本，旧版本保留一段时间。
- `DELETE`：将行标记为删除，但旧版本也不会立即从数据文件中移除。
- 只要仍有活动事务可能通过自己的快照看到旧版本，数据库就必须保留它。
- 当旧版本不再可能被任何活动事务看到时，它才成为可以清理的 **dead tuple（死元组）**。

持续更新和删除会积累 dead tuples，占用表和索引空间。如果不及时清理，表文件可能不断增长，扫描和维护成本也会增加。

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
    "rankSpacing": 60
  }
}}%%
flowchart LR
    %% 节点定义
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>行的旧版本 V1</div>"]:::box
    B["<div style='text-align:center; line-height:1.4; font-weight:bold;'>新版本 V2</div>"]:::box
    C["<div style='text-align:center; line-height:1.4; font-weight:bold;'>旧版本暂时保留</div>"]:::box
    
    %% 虚线判断框
    D["<div style='text-align:center; line-height:1.4; font-weight:bold; padding: 4px 10px;'>还有活动事务可能看到 V1？</div>"]:::dashBox
    
    E["<div style='text-align:center; line-height:1.4; font-weight:bold;'>必须继续保留</div>"]:::box
    F["<div style='text-align:center; line-height:1.4; font-weight:bold;'>成为可清理的 dead tuple</div>"]:::box
    G["<div style='text-align:center; line-height:1.4; font-weight:bold;'>VACUUM<br>清理并回收可复用空间</div>"]:::box

    %% 连线关系
    A -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:12px;'>UPDATE</div>"| B
    A --> C
    C --> D
    
    %% 先声明的分支排在上方
    D -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:12px;'>有</div>"| E
    %% 后声明的分支排在下方
    D -->|"<div style='text-align:center; font-weight:bold; background:#fff; border:1px solid #cbd5e1; border-radius:20px; padding:2px 12px; color:#0a3d91; font-size:12px;'>没有</div>"| F
    
    F --> G

    %% 样式定义
    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    classDef dashBox fill:#f4f8ff,stroke:#9bc3f5,stroke-width:1.5px,stroke-dasharray: 4 4,color:#0a3d91,rx:10px,ry:10px
    
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

这里的“死”不是指磁盘上的内容已经立刻消失，而是指该版本已不再对任何需要它的事务可见，因而可以由 VACUUM 回收。

---

## 2. VACUUM 做什么？为什么文件通常不会变小？

执行普通 `VACUUM` 时，PostgreSQL 会检查表中的旧版本，清理可以移除的 dead tuples，并让相应空间重新供后续写入使用。

它还会维护可见性映射（visibility map），帮助数据库判断哪些数据页对所有事务都可见、哪些页已经冻结。

这些信息也能帮助 index-only scan 减少访问表数据页的次数。

```sql
VACUUM users;
```

**普通 VACUUM 的主要目标是让空间可以在表内部重用，而不是把表文件压缩到更小。**

 例如，删除大量记录后，文件可能仍保持原来的大小。

后续插入数据时，PostgreSQL 可以优先使用已经回收的空间，而不必一味扩展文件。

需要区分三种情况：

| 操作               | 主要作用                                   | 是否通常归还空间给操作系统                                   |
| ------------------ | ------------------------------------------ | ------------------------------------------------------------ |
| `VACUUM`           | 清理 dead tuples，让表内空间可重用         | 通常不会；但可能截断表末尾连续的空页                         |
| `VACUUM (ANALYZE)` | 清理 dead tuples，并更新查询规划器统计信息 | 与普通 VACUUM 相同                                           |
| `VACUUM FULL`      | 重写整张表，压缩空闲空间                   | 会，但速度较慢、需要额外磁盘空间，并取得 `ACCESS EXCLUSIVE` 锁 |

普通 `VACUUM` 默认会尝试截断表文件末尾连续的空页，因此在满足条件时，文件也可能略微缩小。不过，位于文件中间的空闲页通常只会留给表内部重用。

`VACUUM FULL` 不适合当作日常清理命令：它需要重写表，在执行期间阻止其他事务访问该表，并且重写过程中需要额外磁盘空间。只有确实需要将大量空闲空间归还给操作系统时，才应评估使用它。

---

## 3. VACUUM 与 ANALYZE：清理和统计信息是两件事

查询规划器（Query Planner）需要统计信息来估算查询会返回多少行、数据分布如何，并据此选择扫描方式和 JOIN 顺序。

- `VACUUM`：主要处理 dead tuples、可重用空间、可见性信息和事务 ID 冻结。
- `ANALYZE`：采样表中的数据，更新规划器使用的列统计信息。

因此，**单独执行 `VACUUM users;` 不等于更新了查询规划器的统计信息**。需要同时执行时，可以使用：

```sql
VACUUM (ANALYZE) users;
```

PostgreSQL 的 autovacuum 会根据各自的触发条件自动执行 `VACUUM` 和 `ANALYZE`；它们是相关但独立的维护工作。

---

## 4. Autovacuum：自动维护

PostgreSQL 默认启用 **autovacuum**。后台进程会根据表的变化情况和配置阈值，判断何时需要清理 dead tuples，或何时需要重新收集统计信息。多数常规应用不需要手动频繁运行 `VACUUM`。

可以检查是否启用：

```sql
SHOW autovacuum;
```

也可以查看用户表最近的 vacuum 时间、dead tuples 估算值等信息：

```sql
SELECT
    relname,
    n_dead_tup,
    last_vacuum,
    last_autovacuum,
    last_analyze,
    last_autoanalyze
FROM pg_stat_user_tables
ORDER BY n_dead_tup DESC;
```

其中 `n_dead_tup` 是统计视图提供的估算值，不应把它当作实时、精确的死元组计数。排查时还应结合表的写入量、查询性能、磁盘增长和 autovacuum 日志等信息。

### 工程实践注意事项

- **不要一开始就随意调高 autovacuum 阈值或关闭它。** 默认配置适合许多常见负载；只有观察到清理跟不上写入、表持续膨胀或维护开销异常后，才应结合具体表的写入模式调整参数。
- **长时间不结束的事务可能妨碍清理。** 只要旧事务仍可能需要旧版本，VACUUM 就不能回收这些版本。应避免事务长时间打开却不提交或回滚。
- **VACUUM 不是备份。** 它不能替代备份，也不能用来恢复误删的数据。
- **普通 VACUUM 不能在事务块中执行。** 不要把它放进显式 `BEGIN ... COMMIT` 事务中运行。
- **清理本身也会消耗 I/O。** 大表或高写入负载下，VACUUM 会产生磁盘读写，应观察其对线上负载的影响，而不是把手动全库清理当作常规操作。

---

## 5. 重要概念补充

**VACUUM 不只是“清垃圾”。** PostgreSQL 还需要通过 VACUUM 冻结足够旧的事务 ID，以避免有限位数的事务 ID 发生 wraparound 后造成可见性判断错误。因此，即使某张表几乎没有 UPDATE 或 DELETE，系统仍可能需要对它执行维护。

另外，VACUUM 并不是 MVCC 垃圾回收这一思想独有的机制。`VACUUM` 是 PostgreSQL 的维护命令和实现方式；其他数据库也有对应的旧版本清理机制。例如 MySQL InnoDB 使用 undo log 和后台 purge 线程清理不再被 MVCC 或回滚需要的旧版本，并不使用 PostgreSQL 的 `VACUUM` 命令。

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
    A["<div style='text-align:center; line-height:1.4; font-weight:bold;'>数据被 UPDATE 或 DELETE</div>"]:::box
    B["<div style='text-align:center; line-height:1.4; font-weight:bold;'>旧行版本暂时保留</div>"]:::box
    C["<div style='text-align:center; line-height:1.4; font-weight:bold;'>旧版本不再被活动事务需要</div>"]:::box
    D["<div style='text-align:center; line-height:1.4; font-weight:bold;'>Autovacuum 或手动<br>VACUUM</div>"]:::box
    
    E["<div style='text-align:center; line-height:1.4; font-weight:bold;'>清理 dead tuples</div>"]:::box
    F["<div style='text-align:center; line-height:1.4; font-weight:bold;'>维护可见性信息与事务 ID 冻结</div>"]:::box
    G["<div style='text-align:center; line-height:1.4; font-weight:bold;'>按条件触发 ANALYZE<br>更新统计信息</div>"]:::box
    
    H["<div style='text-align:center; line-height:1.4; font-weight:bold;'>空间可供表内部重用</div>"]:::box

    %% 连线关系
    A --> B
    B --> C
    C --> D
    
    %% 分叉：控制声明顺序以调整左右布局
    D --> E
    D --> F
    D --> G
    
    E --> H

    %% 样式定义
    classDef box fill:#e8f1ff,stroke:#b5cbf5,stroke-width:1.5px,color:#0a3d91,rx:10px,ry:10px
    
    linkStyle default stroke:#a0b3c6,stroke-width:1.5px
```

**本节要点：** MVCC 为并发事务保留旧版本；VACUUM 在旧版本不再需要后清理它们，并让空间可被重用。普通 VACUUM 通常不会压缩表文件；查询统计信息由 ANALYZE 更新；日常维护通常交给 autovacuum，只有在有监控证据时才考虑调优。

---

## 参考资料

- [PostgreSQL 18 — Routine Vacuuming](https://www.postgresql.org/docs/18/routine-vacuuming.html)
- [PostgreSQL 18 — VACUUM](https://www.postgresql.org/docs/18/sql-vacuum.html)
- [PostgreSQL 18 — Vacuuming configuration](https://www.postgresql.org/docs/18/runtime-config-vacuum.html)
- [MySQL 8.4 — InnoDB Purge Configuration](https://dev.mysql.com/doc/refman/8.4/en/innodb-purge-configuration.html)