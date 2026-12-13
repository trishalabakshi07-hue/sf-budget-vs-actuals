# Budget vs. Actuals: how the numbers are built

*For department finance managers. No technical background needed.*

## What this gives you

For each department and fiscal year, you get four numbers, with spending and revenue always shown separately:

- **Budget**: what was approved
- **Actual**: what has been spent or collected so far
- **Variance**: actual minus budget. A positive number means more than budgeted. For spending that means over budget. For revenue it means more was collected than expected.
- **% of budget used**: actual divided by budget

You can view these at the department level, roll them up to the Organization Group, or drill down to individual programs. The same roll-ups work for account types (Character → Object → Sub-object) and funds (Fund Type → Fund → Fund Category).

## Where the numbers come from

1. **Copy.** Every day we copy two tables from the City's financial system unchanged: approved budgets and actual spending and revenue.
2. **Clean.** We apply the same rules to both tables. Fiscal years are stored as numbers. Codes are standardized, so " pol" and "POL" count as the same department. Lines with a blank code go into an "Unassigned" group instead of being dropped, so every dollar is counted.
3. **Line up.** Budget and actuals are matched on the same accounting codes. If something has a budget but no spending yet, it still appears, with an actual of $0. Spending that had no budget also appears, with a budget of $0.
4. **Check.** Before any numbers are published, automated checks confirm that the totals match the source system to the cent for every fiscal year. If a check fails, the new numbers are not published and the data team is alerted.

## Comparing like with like

Not all spending can fairly be compared with the annual budget, so every line is labeled with a scope:

- **Annual operating**: the yearly operating budget. This is what "over or under budget" means in the dashboard.
- **Debt service**: shown separately, because departments budget it in different ways.
- **Transfers and reserves**: money moving between City funds, not spending.
- **Projects, grants and other**: budgets that last several years, so one year's percentage says little.
- **Outside annual budget**: pension and other trust funds, and related agencies such as the Retirement System and the school districts.

Every dollar is still included in the totals. The labels only decide which dollars are compared.

## Things to know

- **The fiscal year runs July 1 to June 30** and is named for the year it ends. FY2026 is July 2025 to June 2026.
- **The current fiscal year is incomplete.** Mid-year, a department showing 40% of its budget used may be right on track. Every row has a flag that says whether its year is complete.
- **Renamed departments or programs** always appear under their current name, including in past years, so trends line up.
- **Budget means the adopted budget.** Supplemental appropriations approved during the year are not in the budget data, so a department that received one will look over budget.
- **Past years can change.** Accounting adjustments to prior years appear the day after they are posted.
